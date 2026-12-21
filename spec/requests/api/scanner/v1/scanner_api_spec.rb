require 'rails_helper'
require Rails.root.join('spec/support/digital_ticket_orders')

# The HTTP layer of the usher scanner API: bearer authentication, pairing,
# live and batch scans, the door list, rate limiting and the JSON error
# envelope. The scan rules themselves are covered by the service specs.
RSpec.describe 'Scanner API v1', type: :request do
  include_context 'digital ticket orders'

  around { |example| travel_to(door_noon) { example.run } }

  let(:api) { '/api/scanner/v1' }
  let(:paired) { pair_device }
  let(:device) { paired.first }
  let(:device_token) { paired.last }

  def pair_device(device = FactoryBot.create(:scanner_device))
    ScannerDevice.pair!(device.issue_pairing_code!)
  end

  def auth(token = device_token)
    { 'Authorization' => "Bearer #{token}" }
  end

  def json
    response.parsed_body
  end

  def zone_offset
    Time.zone.now.formatted_offset
  end

  def expect_zoned_time(value)
    expect(Time.iso8601(value)).to be_a(Time)
    expect(value).to end_with(zone_offset)
  end

  def post_scan(body, headers = auth)
    post "#{api}/scans", params: body, headers: headers, as: :json
  end

  def post_batch(body, headers = auth)
    post "#{api}/scans/batch", params: body, headers: headers, as: :json
  end

  describe 'authentication' do
    def expect_unauthorized
      expect(response).to have_http_status(:unauthorized)
      expect(json['error']).to eq('unauthorized')
      expect(json['message']).to be_present
      expect(response.headers['WWW-Authenticate']).to eq('Bearer')
    end

    it 'rejects a request with no Authorization header' do
      get "#{api}/status", as: :json
      expect_unauthorized
    end

    it 'rejects a malformed Authorization header' do
      get "#{api}/status", headers: { 'Authorization' => "Token #{device_token}" }, as: :json
      expect_unauthorized
    end

    it 'rejects an unknown token' do
      get "#{api}/status", headers: auth('not-a-real-token'), as: :json
      expect_unauthorized
    end

    it "rejects a revoked device's token" do
      device.revoke!
      get "#{api}/status", headers: auth, as: :json
      expect_unauthorized
    end

    it 'answers status for a valid token and records when the device was seen' do
      expect(device.last_seen_at).to be_nil

      get "#{api}/status", headers: auth, as: :json

      expect(response).to have_http_status(:ok)
      expect(json['device']).to eq('id' => device.id, 'name' => device.name, 'venue' => nil)
      expect(json['api_version']).to eq(1)
      expect_zoned_time(json['server_time'])
      expect(device.reload.last_seen_at).to eq(Time.current)
    end
  end

  describe 'GET /status pretend_time' do
    it 'is null when no pretend time is set' do
      get "#{api}/status", headers: auth, as: :json

      expect(json).to have_key('pretend_time')
      expect(json['pretend_time']).to be_nil
    end

    it 'is the pretend time as ISO 8601 when one is set' do
      pretend = Time.zone.local(2027, 2, 17, 13, 0)
      allow(DigitalTicket).to receive(:pretend_time).and_return(pretend)

      get "#{api}/status", headers: auth, as: :json

      expect(json['pretend_time']).to eq(pretend.iso8601)
      expect(json['pretend_time']).to end_with(pretend.formatted_offset)
      expect(Time.iso8601(json['server_time'])).to eq(Time.current)
    end
  end

  describe 'POST /pairing' do
    let(:unpaired) { FactoryBot.create(:scanner_device) }
    let!(:code) { unpaired.issue_pairing_code! }

    it 'trades a valid code for a token that authenticates' do
      post "#{api}/pairing", params: { pairing_token: code }, as: :json

      expect(response).to have_http_status(:created)
      expect(json['device']).to eq('id' => unpaired.id, 'name' => unpaired.name, 'venue' => nil)
      expect_zoned_time(json['server_time'])
      token = json['device_token']
      expect(token).to be_present

      get "#{api}/status", headers: auth(token), as: :json
      expect(response).to have_http_status(:ok)
      expect(json['device']['id']).to eq(unpaired.id)
    end

    it 'refuses the same code a second time' do
      post "#{api}/pairing", params: { pairing_token: code }, as: :json
      post "#{api}/pairing", params: { pairing_token: code }, as: :json

      expect(response).to have_http_status(:unprocessable_entity)
      expect(json['error']).to eq('pairing_failed')
      expect(json['message']).to be_present
    end

    it 'refuses an expired code' do
      travel 16.minutes
      post "#{api}/pairing", params: { pairing_token: code }, as: :json

      expect(response).to have_http_status(:unprocessable_entity)
      expect(json['error']).to eq('pairing_failed')
    end

    [
      ['an unknown code', { pairing_token: 'nope' }],
      ['a missing code', {}],
      ['a non-string code', { pairing_token: 12_345 }],
      ['a list as the code', { pairing_token: %w[a b] }]
    ].each do |label, body|
      it "refuses #{label}" do
        post "#{api}/pairing", params: body, as: :json

        expect(response).to have_http_status(:unprocessable_entity)
        expect(json['error']).to eq('pairing_failed')
      end
    end
  end

  describe 'POST /scans' do
    let(:order) { door_order }

    it 'admits a digital order from its ticket URL' do
      post_scan(ticket_token: DigitalTicket.url_for(order))

      expect(response).to have_http_status(:ok)
      expect(json['result']).to eq('admitted')
      expect(json['order_id']).to eq(order.id)
      expect(json['holder_name']).to be_present
      expect(json['seating']).to be_present
      expect(json.key?('seats') || json.key?('ticket_count')).to be(true)
      expect(json['production']).to eq('Regular Play')
      expect_zoned_time(json['performance_at'])

      order.reload
      expect(order.status).to eq(Order::FULFILLED)
      expect(order.fulfilled_via).to eq('digital')
    end

    it 'answers already_admitted with the first admission on a second scan' do
      post_scan(ticket_token: order.ticket_token)
      post_scan(ticket_token: order.ticket_token)

      expect(response).to have_http_status(:ok)
      expect(json['result']).to eq('already_admitted')
      expect_zoned_time(json['first_admitted_at'])
      expect(json['first_admitted_via']).to eq('digital')
      expect(json['first_admitted_by']).to eq(device.name)
      expect_zoned_time(json['performance_at'])
    end

    it 'answers wrong_performance for a scan outside the admission window' do
      travel_to(order.performance.performance_at + 3.hours)

      post_scan(ticket_token: order.ticket_token)

      expect(response).to have_http_status(:ok)
      expect(json['result']).to eq('wrong_performance')
      expect(json['message']).to start_with('Ticket is for another performance: ')
      expect(order.reload.status).to eq(Order::PROCESSED)
    end

    it 'answers not_valid for a code that matches no ticket' do
      post_scan(ticket_token: 'garbage')

      expect(response).to have_http_status(:ok)
      expect(json['result']).to eq('not_valid')
    end

    [
      ['a missing ticket_token', {}],
      ['a non-string ticket_token', { ticket_token: 42 }]
    ].each do |label, body|
      it "refuses #{label}" do
        expect { post_scan(body) }.not_to change(TicketScan, :count)

        expect(response).to have_http_status(:unprocessable_entity)
        expect(json['error']).to eq('invalid')
        expect(json['message']).to be_present
      end
    end

    ['2026-12-19T19:05:00', '2026-12-19', 'last tuesday', '2026-13-45T25:61:00-06:00'].each do |value|
      it "refuses scanned_at #{value.inspect}" do
        expect { post_scan(ticket_token: order.ticket_token, scanned_at: value) }.not_to change(TicketScan, :count)

        expect(response).to have_http_status(:unprocessable_entity)
        expect(json['error']).to eq('invalid')
        expect(json['message']).to eq('scanned_at must be an ISO 8601 time with a UTC offset.')
      end
    end

    it 'refuses a client_scan_id longer than 255 characters' do
      post_scan(ticket_token: order.ticket_token, client_scan_id: 'x' * 256)

      expect(response).to have_http_status(:unprocessable_entity)
      expect(json['error']).to eq('invalid')
    end

    it 'answers a repeated client_scan_id with the same body and one scan' do
      body = { ticket_token: order.ticket_token, client_scan_id: 'scan-1' }

      expect { post_scan(body) }.to change(TicketScan, :count).by(1)
      first = response.body
      expect { post_scan(body) }.not_to change(TicketScan, :count)

      expect(response).to have_http_status(:ok)
      expect(response.body).to eq(first)
    end
  end

  describe 'POST /scans/batch' do
    let(:batch_performance) { door_performance(regular_production) }
    let(:good_order) { door_order(performance: batch_performance) }
    let(:skipped_order) { door_order(performance: batch_performance) }
    let(:scanned_at) { 20.minutes.ago }
    let(:items) do
      [
        { ticket_token: good_order.ticket_token, client_scan_id: 'b-1', scanned_at: scanned_at.iso8601 },
        { ticket_token: skipped_order.ticket_token, scanned_at: scanned_at.iso8601 },
        { ticket_token: 'unknown-code', client_scan_id: 'b-3', scanned_at: scanned_at.iso8601 }
      ]
    end

    it 'answers each item in order and logs the scans as offline' do
      expect { post_batch(scans: items) }.to change(TicketScan, :count).by(2)

      expect(response).to have_http_status(:ok)
      first, second, third = json['results']
      expect(json['results'].size).to eq(3)

      expect(first).to include('client_scan_id' => 'b-1', 'result' => 'admitted', 'order_id' => good_order.id)
      expect(second).to eq('client_scan_id' => nil, 'error' => 'invalid', 'message' => 'client_scan_id is missing.')
      expect(third).to include('client_scan_id' => 'b-3', 'result' => 'not_valid')

      good_order.reload
      expect(good_order.status).to eq(Order::FULFILLED)
      expect(good_order.fulfilled_at).to be_within(1.second).of(scanned_at)
      expect(skipped_order.reload.status).to eq(Order::PROCESSED)
      expect(TicketScan.where(scanner_device: device).pluck(:offline)).to all(be(true))
    end

    it 'changes nothing and answers the same when the batch is re-posted' do
      post_batch(scans: items)
      first = response.body

      expect { post_batch(scans: items) }.not_to change(TicketScan, :count)
      expect(response).to have_http_status(:ok)
      expect(response.body).to eq(first)
    end

    [['missing', {}], ['not a list', { scans: { ticket_token: 'x' } }], ['a string', { scans: 'x' }]].each do |label, body|
      it "refuses scans that is #{label}" do
        post_batch(body)

        expect(response).to have_http_status(:unprocessable_entity)
        expect(json['error']).to eq('invalid')
      end
    end

    it 'refuses more than 500 items and logs nothing' do
      too_many = Array.new(501) do |i|
        { ticket_token: good_order.ticket_token, client_scan_id: "c-#{i}", scanned_at: scanned_at.iso8601 }
      end

      expect { post_batch(scans: too_many) }.not_to change(TicketScan, :count)
      expect(response).to have_http_status(:payload_too_large)
      expect(json['error']).to eq('batch_too_large')
      expect(good_order.reload.status).to eq(Order::PROCESSED)
    end

    it 'answers a non-object item with an invalid slot' do
      post_batch(scans: ['just a string', items.first])

      expect(response).to have_http_status(:ok)
      expect(json['results'].first).to eq('client_scan_id' => nil, 'error' => 'invalid',
                                          'message' => 'Each scan must be an object.')
      expect(json['results'].second['result']).to eq('admitted')
    end
  end

  describe 'GET /door_list' do
    it "lists today's tickets by digest, never by raw token" do
      order = door_order(date: door_date)

      get "#{api}/door_list", headers: auth, as: :json

      expect(response).to have_http_status(:ok)
      expect(json.keys).to include('generated_at', 'date', 'performances', 'tickets')
      expect(json['date']).to eq(door_date.iso8601)
      entry = json['tickets'].find { |ticket| ticket['order_id'] == order.id }
      expect(entry['token_digest']).to eq(Digest::SHA256.hexdigest(order.ticket_token))
      expect(entry.keys).not_to include('ticket_token')
      expect(entry.values).not_to include(order.ticket_token)
      expect(response.body).not_to include(order.ticket_token)
    end

    it 'publishes the admission window and each ticket performance time' do
      order = door_order(date: door_date)

      get "#{api}/door_list", headers: auth, as: :json

      expect(json['admission_window_seconds']).to eq(5400)
      entry = json['tickets'].find { |ticket| ticket['order_id'] == order.id }
      expect(Time.iso8601(entry['performance_at'])).to eq(order.performance.performance_at)
    end

    it "is the pretend time's day and carries pretend_time when one is set" do
      pretend_date = door_date + 90.days
      pretend = Time.zone.local(pretend_date.year, pretend_date.month, pretend_date.day, 13)
      pretend_order = door_order(date: pretend_date)
      today_order = door_order(date: door_date)
      allow(DigitalTicket).to receive(:pretend_time).and_return(pretend)

      get "#{api}/door_list", headers: auth, as: :json

      expect(json['date']).to eq(pretend_date.iso8601)
      expect(json['pretend_time']).to eq(pretend.iso8601)
      order_ids = json['tickets'].pluck('order_id')
      expect(order_ids).to include(pretend_order.id)
      expect(order_ids).not_to include(today_order.id)
    end

    it 'has no pretend_time key when none is set' do
      get "#{api}/door_list", headers: auth, as: :json

      expect(json).not_to have_key('pretend_time')
    end

    it 'requires authentication' do
      get "#{api}/door_list", as: :json

      expect(response).to have_http_status(:unauthorized)
    end
  end

  describe 'a device assigned to a venue' do
    let(:studio_two) do
      FactoryBot.create(:venue, location: door_location, name: 'Studio Two').tap do |venue|
        FactoryBot.create(:visit_block, :digital_ticket, location: door_location, venues: [venue])
      end
    end
    let(:studio_two_production) do
      FactoryBot.create(:production, theater: door_theater, venue: studio_two, name: 'Studio Two Play',
                                     production_class: Production::PRIMETIME)
    end
    let(:paired) { pair_device(FactoryBot.create(:scanner_device, name: 'Studio One Door', venue: door_venue)) }
    let(:elsewhere) { door_order(studio_two_production) }

    def another_venue_message(order)
      performance = order.performance
      "Ticket is for another venue: Studio Two, #{performance.performance_date.strftime('%m/%d/%Y')} " \
        "at #{performance.performance_at.strftime('%-l:%M%p')}"
    end

    it 'names the venue in the pairing payload' do
      unpaired = FactoryBot.create(:scanner_device, name: 'Studio Two Door', venue: studio_two)

      post "#{api}/pairing", params: { pairing_token: unpaired.issue_pairing_code! }, as: :json

      expect(response).to have_http_status(:created)
      expect(json['device']).to eq('id' => unpaired.id, 'name' => 'Studio Two Door', 'venue' => 'Studio Two')
    end

    it 'names the venue in the status payload' do
      get "#{api}/status", headers: auth, as: :json

      expect(response).to have_http_status(:ok)
      expect(json['device']).to eq('id' => device.id, 'name' => 'Studio One Door', 'venue' => door_venue.name)
    end

    it "lists only its venue's performances and tickets in the door list and names the venue" do
      here = door_order
      elsewhere

      get "#{api}/door_list", headers: auth, as: :json

      expect(response).to have_http_status(:ok)
      expect(json['venue']).to eq(door_venue.name)
      expect(json['performances'].pluck('id')).to eq([here.performance_id])
      expect(json['tickets'].pluck('order_id')).to eq([here.id])
    end

    it 'has no venue key in the door list of a device without a venue' do
      unassigned_token = pair_device.last

      get "#{api}/door_list", headers: auth(unassigned_token), as: :json

      expect(response).to have_http_status(:ok)
      expect(json).not_to have_key('venue')
    end

    it "answers a live scan of another venue's ticket as wrong_performance naming that venue" do
      post_scan(ticket_token: elsewhere.ticket_token)

      expect(response).to have_http_status(:ok)
      expect(json['result']).to eq('wrong_performance')
      expect(json['message']).to eq(another_venue_message(elsewhere))
      expect(elsewhere.reload.status).to eq(Order::PROCESSED)
    end

    it "answers a batched scan of another venue's ticket as wrong_performance naming that venue" do
      here = door_order
      items = [
        { ticket_token: elsewhere.ticket_token, client_scan_id: 'v-1', scanned_at: 5.minutes.ago.iso8601 },
        { ticket_token: here.ticket_token, client_scan_id: 'v-2', scanned_at: 5.minutes.ago.iso8601 }
      ]

      post_batch(scans: items)

      expect(response).to have_http_status(:ok)
      first, second = json['results']
      expect(first).to include('client_scan_id' => 'v-1', 'result' => 'wrong_performance',
                               'message' => another_venue_message(elsewhere), 'order_id' => elsewhere.id)
      expect(second).to include('client_scan_id' => 'v-2', 'result' => 'admitted')
      expect(elsewhere.reload.status).to eq(Order::PROCESSED)
    end
  end

  describe 'rate limiting' do
    before { allow(Rails.cache).to receive(:increment).and_return(999) }

    it 'limits pairing' do
      post "#{api}/pairing", params: { pairing_token: 'whatever' }, as: :json

      expect(response).to have_http_status(:too_many_requests)
      expect(json['error']).to eq('rate_limited')
      expect(json['message']).to be_present
    end

    it 'limits scans' do
      order = door_order
      post_scan(ticket_token: order.ticket_token)

      expect(response).to have_http_status(:too_many_requests)
      expect(json['error']).to eq('rate_limited')
      expect(order.reload.status).to eq(Order::PROCESSED)
    end
  end

  describe 'error envelope' do
    it 'answers 400 for a body that is not valid JSON' do
      post "#{api}/scans", params: '{"ticket_token": ', headers: auth.merge('CONTENT_TYPE' => 'application/json')

      expect(response).to have_http_status(:bad_request)
      expect(json['error']).to eq('bad_request')
    end

    it 'answers 500 without the exception text for an unexpected error' do
      unless Api::Scanner::V1::BaseController::RESCUE_UNEXPECTED
        skip 'RAILS_RAISE_ERRORS is set, so the API does not rescue unexpected errors here'
      end
      allow(DigitalTicket::Scan).to receive(:call).and_raise(RuntimeError, 'secret internals')
      allow(ExceptionNotifier).to receive(:notify_exception) if defined?(ExceptionNotifier)

      post_scan(ticket_token: door_order.ticket_token)

      expect(response).to have_http_status(:internal_server_error)
      expect(json['error']).to eq('server_error')
      expect(json['message']).to be_present
      expect(response.body).not_to include('secret internals')
      expect(response.body).not_to include('RuntimeError')
    end
  end

  describe 'parameter logging' do
    let(:log_path) { Rails.root.join('log/test.log') }

    def logged_during
      start = File.size?(log_path).to_i
      yield
      Rails.logger.flush if Rails.logger.respond_to?(:flush)
      File.open(log_path) do |file|
        file.seek(start)
        file.read
      end
    end

    it 'filters ticket_token and pairing_token' do
      order = door_order
      pairing_code = FactoryBot.create(:scanner_device).issue_pairing_code!

      logged = logged_during do
        post_scan(ticket_token: order.ticket_token)
        post "#{api}/pairing", params: { pairing_token: pairing_code }, as: :json
      end

      # The request lines only: debug-level SQL logging echoes the token in
      # the order lookup's WHERE clause, which is outside this filter.
      request_lines = logged.lines.grep(/Started POST|Parameters:/).join
      expect(request_lines).to match(/"ticket_token"\s*=>\s*"\[FILTERED\]"/)
      expect(request_lines).to match(/"pairing_token"\s*=>\s*"\[FILTERED\]"/)
      expect(request_lines).not_to include(order.ticket_token)
      expect(request_lines).not_to include(pairing_code)
      expect(logged).not_to include(pairing_code)
    end
  end
end
