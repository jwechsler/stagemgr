# Rack-Attack Operations Runbook

Production monitoring and incident-response guide for the rate limiter installed at `config/initializers/rack_attack.rb`.

## Conventions

Commands are shown with the Docker Compose layout used in staging. On the production host set these once per shell so the snippets below work verbatim:

```bash
export COMPOSE='docker compose -f /path/to/site/docker-compose.yml'
alias redis-cli="$COMPOSE exec -T redis redis-cli"
alias rails-runner="$COMPOSE exec -T stagemgr bash -c 'cd /var/www/stagemgr && bundle exec rails runner'"
```

Adjust paths to wherever `site/docker-compose.yml` lives on the production box.

## At deploy — one-time verification

Run all five. All should return the expected output. If any fail, rate limiting is not active.

### 1. Middleware is registered

```bash
rails-runner 'puts Rails.application.middleware.middlewares.map(&:name).grep(/Attack/).first'
```

**Expected:** `Rack::Attack`

### 2. Redis connectivity

```bash
rails-runner 'puts Rack::Attack.cache.store.redis.ping'
```

**Expected:** `PONG`

### 3. Throttles loaded

```bash
rails-runner 'puts Rack::Attack.throttles.keys.inspect'
```

**Expected:** `["req/ip", "logins/ip", "orders-post/ip"]`

The measured limits are listed apart while they only log:

```bash
rails-runner 'puts Rack::Attack.configuration.instance_variable_get(:@tracks).keys.inspect'
```

**Expected:** `["scanner/ip", "stripe-webhook/ip"]`. Once `refuse_over_measured_limits` is on, they appear among the throttles instead.

### 4. `maxmemory-policy` is safe for Resque

```bash
redis-cli config get maxmemory-policy
```

**Expected:** `noeviction` or `volatile-lru`. Anything starting with `allkeys-` is unsafe — it can evict pending Resque jobs silently. Fix with:

```bash
redis-cli config set maxmemory-policy noeviction
redis-cli config rewrite
```

### 5. Staff safelist loaded

```bash
rails-runner 'puts Rack::Attack.safelists.keys.inspect'
```

**Expected:** `["staff-session"]`

## Day-to-day monitoring

### Tail throttle events live

```bash
$COMPOSE exec -T stagemgr tail -F /var/www/stagemgr/log/production.log | grep '\[rack-attack\]'
```

Lines look like:

```
[rack-attack] throttled matched=logins/ip ip=203.0.113.99 path=/tickets/user_session
```

A measured limit writes one line for an address when it first passes the limit in a period, and refuses nothing:

```
[rack-attack] over limit, not refused matched=scanner/ip ip=203.0.113.99 limit=3000 period=300
```

The measured limits, refused or not, are also noted once per address and period in `log/notices/rate-limits-<date>.log`.

### How many distinct actors are currently tracked

```bash
redis-cli --scan --pattern 'stagemgr:production:rack-attack:*' | wc -l
```

Normal steady state is tens to low hundreds. A sudden jump to thousands suggests a distributed probe.

### Top throttled IPs in the last hour

```bash
$COMPOSE exec -T stagemgr bash -c "grep '\[rack-attack\] throttled' /var/www/stagemgr/log/production.log \
  | tail -5000 \
  | grep -oE 'ip=[0-9.]+' \
  | sort | uniq -c | sort -rn | head -20"
```

Run this after any alert. IPs appearing repeatedly are candidates for the permanent blocklist (see Incident Response).

### Redis errors from rack-attack

If rack-attack loses Redis it fails **open** — requests are not throttled, and warnings log instead of erroring. Watch for them:

```bash
$COMPOSE exec -T stagemgr grep 'rack-attack cache error' /var/www/stagemgr/log/production.log | tail
```

Any hits here mean the rate limiter was temporarily disabled. Investigate Redis health.

## Inspecting a specific IP

### See current counters for an IP

```bash
redis-cli --scan --pattern 'stagemgr:production:rack-attack:*203.0.113.99*'
```

Then for each key returned:

```bash
redis-cli get <key>
redis-cli ttl <key>
```

The integer is the request count in the current window; the TTL is seconds until reset.

### Unblock a legitimate user who got throttled

Delete their counter keys — they can retry immediately:

```bash
redis-cli --scan --pattern 'stagemgr:production:rack-attack:*203.0.113.99*' | xargs redis-cli del
```

## Incident response

### Persistent attacker — permanent block

Add an explicit blocklist entry to `config/initializers/rack_attack.rb` and deploy. Example:

```ruby
Rack::Attack.blocklist('persistent-probe-source') do |req|
  ['149.50.116.31', '198.51.100.42'].include?(req.ip)
end
```

Blocklisted requests return 403 without touching the rate limit counters — cheaper than throttling.

### Ephemeral block without a deploy

For a fast, no-deploy block, push an IP directly into Redis under the key rack-attack checks for its Fail2Ban-style blocklist. Expires automatically:

```bash
# Block 1.2.3.4 for 1 hour
rails-runner 'Rack::Attack.cache.store.write("rack::attack:allow2ban:ban:1.2.3.4", 1, expires_in: 3600)'
```

Verify by making a request from that IP — should return 403. This is a stopgap; follow up with a proper blocklist rule in the initializer if the block needs to stick.

### False positives — legitimate traffic tripping a throttle

The two likely causes:

1. **Kiosk or venue NAT** — many patrons sharing one public IP. Bump the limit on `req/ip`, or switch the discriminator to session id for that path. Edit the initializer, deploy, restart Passenger.
2. **Single-page app making burst calls** — check whether the throttle is `req/ip` or `orders-post/ip`. If it's the orders throttle, the limit is 30 POSTs/min which should comfortably accommodate a checkout flow; investigate whether a client-side bug is flooding.

### Full reset (nuclear option)

If a bad rule is causing a broad outage and you can't deploy a fix immediately, disable rack-attack at runtime:

```bash
rails-runner 'Rack::Attack.enabled = false'
```

Note this only affects the single worker the `rails runner` command hits. To disable across all Passenger workers, touch `tmp/restart.txt` after adding `Rack::Attack.enabled = false` somewhere in the initializer, or comment the `require 'rack/attack'` line and restart.

Also works: flush **just** the rack-attack keys without touching Resque:

```bash
redis-cli --scan --pattern 'stagemgr:production:rack-attack:*' | xargs redis-cli del
```

## Current throttle configuration

Reference — copy of what's in `config/initializers/rack_attack.rb` at time of writing:

| Name | Limit | Window | Scope |
|---|---|---|---|
| `req/ip` | 300 | 5 min | All requests, excludes `/assets`, `/favicon`, the scanner API and `/stripecb`; signed-in users exempt |
| `logins/ip` | 10 | 1 min | POST to `/user_session` or `/login` |
| `orders-post/ip` | 30 | 1 min | POST to `/ticket_orders`, `/donation_orders`, `/membership_orders`, `/flex_pass_orders`; signed-in users exempt |
| `scanner/ip` (measured) | 3000 | 5 min | `/api/scanner/`; refused with the scanner API's JSON answer |
| `stripe-webhook/ip` (measured) | 600 | 5 min | `/stripecb` |

### Measured limits

The limits marked *measured* only log until `refuse_over_measured_limits: true` is set in `config/server.yml`. Set it once the log shows that real traffic stays under them, and restart. To undo it, set it to `false` and restart; no deploy is needed.

Throttled responses include `Retry-After`, `RateLimit-Limit`, `RateLimit-Remaining`, `RateLimit-Reset` headers.

### Signed-in users are exempt

Requests from a signed-in staff user (administrator or box office, status not `Inactive`) match the `staff-session` safelist and skip every limit, so staff sharing one office IP never lock each other out. Any other signed-in, active user (a theater user) is exempt from `req/ip` and `orders-post/ip`. Visitors are throttled as usual.

The check lives in `lib/rack_attack/staff_session.rb`. It reads the two keys Authlogic's `UserSession` writes into the Rails session, `user_credentials` (the persistence token) and `user_credentials_id` (the user id), and confirms them against the `users` table: matching id and `persistence_token`, not inactive and, for the safelist, a staff flag set. A logged-out, stale or tampered session does not match. The result is memoised in `Rails.cache` for 60 seconds, keyed on the user id and a SHA-256 hash of the token (never the token itself, since the default file cache store puts the key in a file name). If the check errors it returns false (the request is throttled normally) and logs `[rack-attack] staff check failed` (or `signed-in check failed`) at WARN. Safelisted requests are not logged.

Verify with deploy check 5 above.

## Related configuration

- Exception-notifier ignore list: `config/environments/production.rb` — suppresses inbox spam from malformed-URL probes.
- Redis URL: `ENV['REDIS_URL']`, shared with Resque. Same instance, key namespace `stagemgr:<env>:rack-attack`.
- Error handler: on Redis failure, rack-attack fails **open** (requests proceed unthrottled) and logs `rack-attack cache error` at WARN.
