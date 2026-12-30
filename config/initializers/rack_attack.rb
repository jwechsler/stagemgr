require 'rack/attack'

redis_url = ENV['REDIS_URL'] || 'redis://localhost:6379'
Rack::Attack.cache.store = ActiveSupport::Cache::RedisCacheStore.new(
  url: redis_url,
  namespace: "stagemgr:#{Rails.env}:rack-attack",
  reconnect_attempts: 1,
  error_handler: lambda { |method:, returning:, exception:|
    Rails.logger.warn("rack-attack cache error (#{method}): #{exception.class}: #{exception.message}")
  }
)

ASSET_PREFIXES = %w[/assets /favicon].freeze
LOGIN_PATH_RE = %r{/(user_session|login)\z}
ORDER_PATH_RE = %r{/(ticket|donation|membership|flex_pass)_orders(\.|/|\z)}

# Signed-in staff (administrator or box office) bypass every throttle below, so
# colleagues behind one office IP never lock each other out.
# This also bypasses logins/ip, which only matters for an already-signed-in
# staff member re-posting the login form.
Rack::Attack.safelist('staff-session') { |req| RackAttack::StaffSession.staff?(req) }

# Matched on path_info, which leaves out the mount point (/tickets).
SCANNER_PATH_RE = %r{\A/api/scanner/}
STRIPE_WEBHOOK_PATH_RE = %r{\A/stripecb(/|\z)}
POLICY_REPORT_PATH_RE = %r{\A/policy_reports\z}

# The limit for visitors. The usher phones and Stripe have limits of their own
# (below), and any signed-in user is exempt. A browser can send several policy
# reports for one page; PolicyReportsController limits what it writes down.
Rack::Attack.throttle('req/ip', limit: 300, period: 5.minutes) do |req|
  next if ASSET_PREFIXES.any? { |p| req.path.include?(p) }
  next if [SCANNER_PATH_RE, STRIPE_WEBHOOK_PATH_RE, POLICY_REPORT_PATH_RE].any? { |re| re.match?(req.path_info) }

  req.ip unless RackAttack::StaffSession.signed_in?(req)
end

# A measured limit is only logged, so that its number can be checked against
# real traffic, until `refuse_over_measured_limits` in config/server.yml is
# true. Then it refuses requests like the others.
measured_limit = lambda do |name, limit:, period:, &discriminator|
  refuse = Rails.configuration.x.server_config['refuse_over_measured_limits'] == true
  Rack::Attack.public_send(refuse ? :throttle : :track, name, limit: limit, period: period, &discriminator)
end

# Several phones at one door can share an address. Each device also has its own
# limits (docs/manual/developer/scanner-api.md).
measured_limit.call('scanner/ip', limit: 3000, period: 5.minutes) do |req|
  req.ip if SCANNER_PATH_RE.match?(req.path_info)
end

measured_limit.call('stripe-webhook/ip', limit: 600, period: 5.minutes) do |req|
  req.ip if STRIPE_WEBHOOK_PATH_RE.match?(req.path_info)
end

Rack::Attack.throttle('logins/ip', limit: 10, period: 1.minute) do |req|
  req.ip if req.post? && LOGIN_PATH_RE.match?(req.path)
end

Rack::Attack.throttle('orders-post/ip', limit: 30, period: 1.minute) do |req|
  req.ip if req.post? && ORDER_PATH_RE.match?(req.path) && !RackAttack::StaffSession.signed_in?(req)
end

Rack::Attack.throttled_responder = lambda do |request|
  match_data = request.env['rack.attack.match_data'] || {}
  now = match_data[:epoch_time] || Time.now.to_i
  retry_after = (match_data[:period] || 60).to_i

  # The scanner app reads the same JSON as from Api::Scanner::V1::BaseController.
  json = SCANNER_PATH_RE.match?(request.path_info)
  headers = {
    'Content-Type' => json ? 'application/json; charset=utf-8' : 'text/plain',
    'Retry-After' => retry_after.to_s,
    'RateLimit-Limit' => match_data[:limit].to_s,
    'RateLimit-Remaining' => '0',
    'RateLimit-Reset' => (now + retry_after).to_s
  }
  if json
    message = 'Too many requests. Wait a moment and try again.'
    next [429, headers, [{ error: 'rate_limited', message: message }.to_json]]
  end

  [429, headers, ["Rate limit exceeded. Try again in #{retry_after} seconds.\n"]]
end

ActiveSupport::Notifications.subscribe('throttle.rack_attack') do |_name, _start, _finish, _id, payload|
  req = payload[:request]
  Rails.logger.warn("[rack-attack] throttled matched=#{req.env['rack.attack.matched']} ip=#{req.ip} path=#{req.path}")
  RackAttack::LimitNotice.record(req, refused: true)
end

# A measured limit that only logs.
ActiveSupport::Notifications.subscribe('track.rack_attack') do |_name, _start, _finish, _id, payload|
  RackAttack::LimitNotice.record(payload[:request], refused: false)
end
