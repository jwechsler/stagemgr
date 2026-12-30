# Scanner API

!!! info "Who this page is for"
    Whoever builds or maintains the usher scanner app,
    [Stagemgr Scan](https://github.com/jwechsler/stagemgr-scan). The staff side of
    digital tickets -- turning them on, pairing devices, what a scan means for
    an order -- is in [Digital Tickets](../house-management/digital-tickets.md).

The scanner API is a small JSON API under `/api/scanner/v1`, relative to the
app's mount point (with Stagemgr under `/tickets`, that is
`https://tickets.example.org/tickets/api/scanner/v1`). A phone pairs once,
receives a device token, and then sends the token with every request.

| Method and path | Purpose | Auth |
|---|---|---|
| `POST /api/scanner/v1/pairing` | Trade a one-time pairing code for a device token | None |
| `GET /api/scanner/v1/status` | Check the token and the connection | Bearer |
| `POST /api/scanner/v1/scans` | Scan one ticket, live | Bearer |
| `POST /api/scanner/v1/scans/batch` | Upload the offline queue | Bearer |
| `GET /api/scanner/v1/door_list` | Today's tickets, for answering offline | Bearer |

Request bodies are JSON (`Content-Type: application/json`). Every response is
JSON. All times are ISO 8601 with a UTC offset, in the server's time zone.

## Tokens and secrets

- **Device token**: returned once, by the pairing call, and never again. The
  server stores only its SHA-256 digest, so a database copy cannot be used to
  scan. Re-pairing a device (**Pair again** in admin) or revoking it makes the
  old token fail at once.
- **Pairing code**: issued by **Pair again** or **Add device**, valid once,
  for 15 minutes. Also stored only as a SHA-256 digest.
- **Ticket token**: 32 URL-safe characters (`[A-Za-z0-9_-]{32}`), carried by
  the ticket's QR code as part of a public URL, `<mount>/t/<ticket token>`.
  Before the order is Fulfilled that page only says to show the code to the
  usher; after, it shows the performance and the seats (or the general
  admission ticket count). The door list gives the token only as a digest.
- `ticket_token` and `pairing_token` are filtered from the Rails request log.

The tokens in the examples below are made up.

## Authentication

Every endpoint except pairing needs:

```http
Authorization: Bearer EXAMPLE-device-token-not-a-real-one-000000
```

A missing, malformed, unknown, re-paired or revoked token gets `401` with
`WWW-Authenticate: Bearer`:

```json
{ "error": "unauthorized", "message": "This scanner is not paired or has been revoked." }
```

## The pairing QR

The pairing page in admin shows a QR code whose text is this JSON:

```json
{
  "v": 1,
  "server": "https://tickets.example.org/tickets/api/scanner/v1",
  "pairing_token": "EXAMPLEpair0"
}
```

`v` is the payload version. `server` is the API base URL, mount point
included; the app sends every later request under it.

## POST /pairing

Request:

```json
{ "pairing_token": "EXAMPLEpair0" }
```

`201 Created`:

```json
{
  "device_token": "EXAMPLE-device-token-not-a-real-one-000000",
  "device": { "id": 7, "name": "Lobby phone 1", "venue": null },
  "server_time": "2026-12-12T18:02:11-06:00"
}
```

`device.venue` is the name of the one venue the device is assigned to, or
`null` when it admits tickets for every venue. A device with a venue admits
only tickets for productions at that venue, and its door list holds only that
venue's performances.

A code that is unknown, already used, expired, or belongs to a revoked device
gets `422`:

```json
{ "error": "pairing_failed", "message": "This pairing code is not valid. Ask an administrator for a new one." }
```

## GET /status

`200`:

```json
{
  "device": { "id": 7, "name": "Lobby phone 1", "venue": null },
  "server_time": "2026-12-12T18:02:40-06:00",
  "api_version": 1,
  "pretend_time": null
}
```

`pretend_time` is the ISO 8601 time the server is pretending it is while the
development setting below is set, otherwise `null`.

Every authenticated request records when the device was last seen (at most
once a minute).

## POST /scans

A live scan. Request:

```json
{
  "ticket_token": "https://tickets.example.org/tickets/t/EXAMPLEticketTOKENnotREAL0000000",
  "client_scan_id": "4f1c2a9e-0d7b-4e43-9a52-6b1f0c3d2e11",
  "scanned_at": "2026-12-12T19:12:05-06:00"
}
```

| Field | Required | Notes |
|---|---|---|
| `ticket_token` | Yes | The scanned text: the QR code's URL or the bare 32-character token. A URL is read by its path alone, which must end in `/t/<ticket token>`; the host is not checked. Anything else answers `not_valid`. |
| `client_scan_id` | No | A string of up to 255 characters, unique per device. When given, a repeat of the same id returns the stored outcome and changes nothing. |
| `scanned_at` | No | Defaults to the server's current time. When given it must be a full ISO 8601 time with a UTC offset (`Z` or `±hh:mm`); a bare date or a time without an offset is refused, because it would otherwise be read as local time. |

Every outcome, `not_valid` included, is `200`: the request worked and the
usher needs the body. Only a malformed request is an error.

### Outcomes

| `result` | `message` | When |
|---|---|---|
| `admitted` | Admitted | A digital order, Processed, with `scanned_at` within 90 minutes of the performance's start, before or after (exactly 90 minutes counts). The order becomes Fulfilled, stamped `fulfilled_via = "digital"` and `fulfilled_at = scanned_at`. |
| `already_admitted` | Already admitted | The order is already Fulfilled (scanned or printed). |
| `wrong_performance` | Ticket is for another performance | A valid order whose production is at a venue the device is not assigned to (see `device.venue`), checked before every outcome below except `not_valid`; or a digital, Processed order with `scanned_at` more than 90 minutes from the performance's start: another day, or another performance the same day. The message ends with the ticket's own performance date and time; when the device has a venue and the ticket's venue is a different one, the message is `Ticket is for another venue:` followed by that venue's name, date and time. |
| `see_box_office` | Send to box office | The order was switched to pickup, is Hold or Unclaimed, is mid-change, or fails validation when admitted. |
| `not_valid` | Not a valid ticket | No order has the token, or the order is Refunded, Canceled, Exchanged or Split. |

An app that meets a `result` it does not know should treat it as
`see_box_office` and show the `message`.

The outcome is decided under a row lock on the order, so two phones scanning
one code get exactly one `admitted`. Every attempt is logged as a ticket scan
with its device, result, time and `offline` flag.

### Response body

An order's details are included whenever the token matched an order. For
reserved seating:

```json
{
  "result": "admitted",
  "message": "Admitted",
  "order_id": 4821,
  "holder_name": "Pat Example",
  "seating": "reserved",
  "seats": ["C-4", "C-5"],
  "production": "Sample Production",
  "performance_at": "2026-12-12T19:30:00-06:00"
}
```

For general admission, `seats` is replaced by the count of in-person,
seat-holding tickets:

```json
{
  "result": "wrong_performance",
  "message": "Ticket is for another performance: 12/13/2026 at 7:30PM",
  "order_id": 4822,
  "holder_name": "Sam Sample",
  "seating": "general",
  "ticket_count": 2,
  "production": "Sample Production",
  "performance_at": "2026-12-13T19:30:00-06:00"
}
```

A device assigned to one venue scanning a ticket for another venue gets
`wrong_performance` with the ticket's venue named. The order is left
unchanged:

```json
{
  "result": "wrong_performance",
  "message": "Ticket is for another venue: Studio Two, 12/12/2026 at 8:00PM",
  "order_id": 4823,
  "holder_name": "Pat Example",
  "seating": "general",
  "ticket_count": 1,
  "production": "Another Sample Production",
  "performance_at": "2026-12-12T20:00:00-06:00"
}
```

`seating` is `"reserved"` or `"general"`. `holder_name` is the order's
"hold under" name, or the buyer's name.

`already_admitted` adds when and how the order was first admitted.
`first_admitted_by` is the admitting device's name for a digital admission,
and `null` otherwise; `first_admitted_at` is `null` for orders fulfilled
before fulfillment times were recorded:

```json
{
  "result": "already_admitted",
  "message": "Already admitted",
  "order_id": 4821,
  "holder_name": "Pat Example",
  "seating": "reserved",
  "seats": ["C-4", "C-5"],
  "production": "Sample Production",
  "performance_at": "2026-12-12T19:30:00-06:00",
  "first_admitted_at": "2026-12-12T19:12:05-06:00",
  "first_admitted_via": "digital",
  "first_admitted_by": "Lobby phone 1"
}
```

`first_admitted_via` is `"digital"`, `"paper"` or `null`.

A token that matches no order:

```json
{ "result": "not_valid", "message": "Not a valid ticket", "order_id": null }
```

## POST /scans/batch

The phone's offline queue, in one request. Request:

```json
{
  "scans": [
    {
      "ticket_token": "EXAMPLEticketTOKENnotREAL0000000",
      "client_scan_id": "4f1c2a9e-0d7b-4e43-9a52-6b1f0c3d2e11",
      "scanned_at": "2026-12-12T19:12:05-06:00"
    },
    {
      "ticket_token": "EXAMPLEotherTOKENnotREAL00000000",
      "client_scan_id": "9b0e7d55-3c1a-4f7e-8d26-1a2b3c4d5e6f"
    }
  ]
}
```

Each item needs `ticket_token`, `client_scan_id` and `scanned_at`, with the
same rules as a live scan. Items are judged in order as offline scans:

- A `scanned_at` later than the server's clock is treated as now.
- An item whose `client_scan_id` this device has already sent returns the
  stored outcome and changes nothing, so a failed upload can simply be sent
  again.
- When an offline scan of an order that another phone has already admitted
  digitally is earlier than the recorded admission, the order's
  `fulfilled_at` moves back to the earlier time.

`200`, one result per item, in order. A valid item is the outcome body with
its `client_scan_id`; an invalid item says why and is not logged:

```json
{
  "results": [
    {
      "client_scan_id": "4f1c2a9e-0d7b-4e43-9a52-6b1f0c3d2e11",
      "result": "admitted",
      "message": "Admitted",
      "order_id": 4821,
      "holder_name": "Pat Example",
      "seating": "reserved",
      "seats": ["C-4", "C-5"],
      "production": "Sample Production",
      "performance_at": "2026-12-12T19:30:00-06:00"
    },
    {
      "client_scan_id": "9b0e7d55-3c1a-4f7e-8d26-1a2b3c4d5e6f",
      "error": "invalid",
      "message": "scanned_at is missing."
    }
  ]
}
```

A `scans` value that is not a list is `422`. More than 500 items is `413`
with `batch_too_large`, and nothing is logged; split the queue and send it
again.

## GET /door_list

Today's digital tickets, for the phone to keep so it can answer while
offline. `admission_window_seconds` and each ticket's `performance_at` let
the phone apply the same 90-minute rule as a live scan. `200`:

```json
{
  "generated_at": "2026-12-12T17:00:00-06:00",
  "date": "2026-12-12",
  "admission_window_seconds": 5400,
  "performances": [
    {
      "id": 912,
      "production": "Sample Production",
      "performance_at": "2026-12-12T19:30:00-06:00",
      "venue": "Main Stage",
      "counts": { "digital_orders": 41, "admitted": 3 }
    }
  ],
  "tickets": [
    {
      "token_digest": "3b1f…e9a0",
      "order_id": 4821,
      "performance_id": 912,
      "performance_at": "2026-12-12T19:30:00-06:00",
      "holder_name": "Pat Example",
      "seating": "reserved",
      "seats": ["C-4", "C-5"],
      "status": "ready"
    }
  ]
}
```

- `performances` lists today's active performances. For a device assigned to
  a venue, the top level carries `"venue": "<venue name>"` and `performances`
  and `tickets` hold only that venue's performances and their orders; for a
  device with no venue the `venue` key is absent and every venue is listed.
- `tickets` lists every order on those performances that has ever been issued
  a ticket token, including orders since switched to pickup. A general
  admission entry has `ticket_count` in place of `seats`. A ticket's
  production name is on its entry in `performances`, matched by
  `performance_id`.
- `token_digest` is the lowercase hex SHA-256 of the ticket token. The phone
  digests the token it scans and looks it up; the list never holds a usable
  ticket code.
- `status` is `ready` (a digital order to scan), `used` (Fulfilled),
  `see_box_office` or `not_valid`, with the same meanings as the scan outcomes.
- `counts.admitted` counts orders on the performance that are Fulfilled and
  were admitted digitally.
- `pretend_time` (ISO 8601 with offset) is added while the development
  setting below is set, and the list is then for that day; otherwise the key
  is absent.

## Development: a pretend time for the scanner

To debug the scanner app against existing development orders, set
`scanner_pretend_time` in the `development:` block of `config/server.yml` to
a date and time, read in the app's time zone:

```yaml
scanner_pretend_time: "2027-02-17 13:00"
```

The scanner API then behaves as if it were always that moment. The clock is
frozen: it does not tick. A value that does not parse is ignored, with a
warning in the log. Production ignores the key whatever it says.

While it is set:

- Scans are judged against the pretend time: an order for a performance
  within 90 minutes of it is admitted, and one for another performance is
  `wrong_performance`. Every other outcome is unchanged.
- `fulfilled_at` and the scan log keep the real scan time.
- `GET /door_list` is the pretend time's day and carries `pretend_time`. A
  client should judge offline scans against `pretend_time`, not its own
  clock, when the door list carries it.
- `GET /status` answers the pretend time in `pretend_time`.
- Admin → Scanner devices and the pairing page show a warning.

## Errors

Every error has the same envelope:

```json
{ "error": "invalid", "message": "ticket_token is missing." }
```

| Status | `error` | When |
|---|---|---|
| `400` | `bad_request` | The body is not valid JSON |
| `401` | `unauthorized` | Missing, unknown, re-paired or revoked device token |
| `413` | `batch_too_large` | A batch of more than 500 scans |
| `422` | `invalid` | A missing or malformed field (`ticket_token`, `client_scan_id`, `scanned_at`, `scans`) |
| `422` | `pairing_failed` | A pairing code that is not valid |
| `429` | `rate_limited` | Too many requests (below) |
| `500` | `server_error` | An unexpected error. The detail goes to the server log and the exception notifier, never to the response. |

`message` is written for an usher to read.

## Rate limits

| Endpoint | Limit | Counted by |
|---|---|---|
| `POST /pairing` | 10 a minute | Client IP address |
| `POST /scans` and `POST /scans/batch` | 120 a minute, together | Device (several phones may share one address) |

A batch upload counts as one request. Over the limit the answer is `429`:

```json
{ "error": "rate_limited", "message": "Too many requests. Wait a moment and try again." }
```

The limits use Rails' `rate_limit`, which counts in the Rails cache store.

The whole API also has a limit of 3,000 requests in 5 minutes per client IP
address (`scanner/ip` in `config/initializers/rack_attack.rb`), well above what
several phones on one address send. It only logs until
`refuse_over_measured_limits` is `true` in `config/server.yml`; then it answers
with the same `429` body. The visitors' limit does not count these requests.
