require 'rails_helper'

# Request specs hit the app without the /tickets sub-URI (Passenger strips it
# in deployment), so the throttled page here is '/'.
RSpec.describe 'Rack::Attack throttling', type: :request do
  let(:test_req_limit) { 3 }

  around do |example|
    original_enabled = Rack::Attack.enabled
    original_store = Rack::Attack.cache.store
    Rack::Attack.enabled = true
    Rack::Attack.cache.store = ActiveSupport::Cache::MemoryStore.new
    example.run
  ensure
    Rack::Attack.cache.store.clear
    Rack::Attack.cache.store = original_store
    Rack::Attack.enabled = original_enabled
  end

  # Swap in a low-limit copy of the configured 'req/ip' throttle, reusing its
  # discriminator block, and put the original object back afterwards.
  before do
    @original_req_ip = Rack::Attack.throttles['req/ip']
    Rack::Attack.throttle('req/ip', limit: test_req_limit, period: @original_req_ip.period, &@original_req_ip.block)
  end

  after { Rack::Attack.throttles['req/ip'] = @original_req_ip }

  def log_in(user)
    post '/user_session', params: { user_session: { email: user.email, password: 'password' } }
    expect(response).to have_http_status(:redirect)
    # Start the count after the login POST so only the GETs below are counted.
    Rack::Attack.cache.store.clear
  end

  def limit_plus_one_gets
    Array.new(test_req_limit + 1) do
      get '/'
      response
    end
  end

  it 'throttles an anonymous visitor on the fourth request with a Retry-After header' do
    responses = limit_plus_one_gets

    expect(responses.first(test_req_limit).map(&:status)).not_to include(429)
    expect(responses.last).to have_http_status(429)
    expect(responses.last.headers['Retry-After']).to be_present
  end

  it 'never throttles a signed-in box office user' do
    log_in(FactoryBot.create(:user, is_box_office_user: true))

    statuses = limit_plus_one_gets.map(&:status)

    expect(statuses).to all(satisfy { |s| [200, 302].include?(s) })
  end

  it 'never throttles a signed-in theater user' do
    log_in(FactoryBot.create(:user, is_administrator: false, is_box_office_user: false))

    expect(limit_plus_one_gets.map(&:status)).not_to include(429)
  end

  it 'notes nothing for the report email when a visitor is throttled' do
    allow(NoticeLog).to receive(:write)

    expect(limit_plus_one_gets.last).to have_http_status(429)
    expect(NoticeLog).not_to have_received(:write)
  end

  it 'throttles a user whose account was made inactive' do
    user = FactoryBot.create(:user, is_administrator: false, is_box_office_user: false)
    log_in(user)
    user.update!(status: User::INACTIVE)

    expect(limit_plus_one_gets.last).to have_http_status(429)
  end

  it 'does not count scanner and Stripe requests toward the visitors limit' do
    (test_req_limit + 1).times { get '/api/scanner/v1/status' }
    (test_req_limit + 1).times { post '/stripecb', params: '{}' }
    expect(response).not_to have_http_status(429)

    get '/'
    expect(response).not_to have_http_status(429)
  end
end

# Loads the initializer's rules under each value of the setting, with the
# original rules put back afterwards.
RSpec.describe 'Rack::Attack measured limits', type: :request do
  around do |example|
    configuration = Rack::Attack.configuration
    original_rules = %i[@safelists @throttles @tracks].index_with { |rules| configuration.instance_variable_get(rules) }
    original_responder = configuration.throttled_responder
    original_enabled = Rack::Attack.enabled
    original_store = Rack::Attack.cache.store
    config = Rails.configuration.x.server_config
    original_setting = config['refuse_over_measured_limits']
    Rack::Attack.enabled = true
    Rack::Attack.cache.store = ActiveSupport::Cache::MemoryStore.new
    example.run
  ensure
    original_rules.each { |name, rules| configuration.instance_variable_set(name, rules) }
    configuration.throttled_responder = original_responder
    config['refuse_over_measured_limits'] = original_setting
    Rack::Attack.cache.store = original_store
    Rack::Attack.enabled = original_enabled
  end

  # The middleware keeps the configuration object it got at boot, so the rules
  # are changed inside it.
  def clear_rules
    %i[@safelists @throttles @tracks].each { |rules| Rack::Attack.configuration.instance_variable_set(rules, {}) }
  end

  # A copy of one configured rule with a limit of 2, as the only rule.
  def use_limit_of_two(name, refuse:)
    rule = Rack::Attack.configuration.tracks.fetch(name).filter
    clear_rules
    Rack::Attack.public_send(refuse ? :throttle : :track, name, limit: 2, period: rule.period, &rule.block)
  end

  before { allow(NoticeLog).to receive(:write) }

  {
    'scanner/ip' => -> { get '/api/scanner/v1/status' },
    'stripe-webhook/ip' => -> { post '/stripecb', params: '{}' }
  }.each do |name, send_request|
    it "logs #{name} once and refuses nothing while it is only measured" do
      use_limit_of_two(name, refuse: false)
      allow(Rails.logger).to receive(:warn)

      statuses = Array.new(5) do
        instance_exec(&send_request)
        response.status
      end

      expect(statuses).not_to include(429)
      expect(Rails.logger).to have_received(:warn).with(/over limit, not refused matched=#{name} ip=127.0.0.1/).once
      expect(NoticeLog).to have_received(:write)
        .with('rate-limits', rule: name, ip: '127.0.0.1', limit: 2, period: 300, refused: false).once
    end

    it "refuses over #{name} once the setting is on" do
      use_limit_of_two(name, refuse: true)
      3.times { instance_exec(&send_request) }

      expect(response).to have_http_status(429)
      expect(NoticeLog).to have_received(:write).with('rate-limits', hash_including(rule: name, refused: true)).once
    end
  end

  it 'answers a refused scanner request with the JSON the scanner API uses' do
    use_limit_of_two('scanner/ip', refuse: true)
    3.times { get '/api/scanner/v1/status' }

    expect(response.media_type).to eq('application/json')
    expect(response.parsed_body).to eq('error' => 'rate_limited',
                                       'message' => 'Too many requests. Wait a moment and try again.')
    expect(response.headers['Retry-After']).to be_present
  end

  it 'registers the limits as the setting says' do
    initializer = Rails.root.join('config/initializers/rack_attack.rb').to_s
    rules = lambda do |setting|
      Rails.configuration.x.server_config['refuse_over_measured_limits'] = setting
      clear_rules
      allow(ActiveSupport::Notifications).to receive(:subscribe)
      silence_warnings { load initializer }
      [Rack::Attack.throttles.keys, Rack::Attack.configuration.tracks.keys]
    end

    expect(rules.call(false)).to eq([%w[req/ip logins/ip orders-post/ip], %w[scanner/ip stripe-webhook/ip]])
    expect(rules.call(true)).to eq([%w[req/ip scanner/ip stripe-webhook/ip logins/ip orders-post/ip], []])
  end
end

# The rules by path, with the app mounted under /tickets as in production.
RSpec.describe 'Rack::Attack rules under a mount point' do
  def request_for(path, method: 'GET')
    env = Rack::MockRequest.env_for(path, 'REMOTE_ADDR' => '203.0.113.7', 'SCRIPT_NAME' => '/tickets', method: method)
    Rack::Attack::Request.new(env)
  end

  def track(name)
    Rack::Attack.configuration.tracks.fetch(name).filter.block
  end

  it 'counts scanner and Stripe requests under their own limits only' do
    visitors = Rack::Attack.throttles['req/ip'].block
    scan = request_for('/api/scanner/v1/scans', method: 'POST')
    webhook = request_for('/stripecb', method: 'POST')

    expect([track('scanner/ip').call(scan), visitors.call(scan)]).to eq(['203.0.113.7', nil])
    expect([track('stripe-webhook/ip').call(webhook), visitors.call(webhook)]).to eq(['203.0.113.7', nil])
    expect(track('scanner/ip').call(webhook)).to be_nil
  end

  it 'counts a page with a similar address as a visitor' do
    page = request_for('/stripecbx')
    expect(Rack::Attack.throttles['req/ip'].block.call(page)).to eq('203.0.113.7')
    expect(track('stripe-webhook/ip').call(page)).to be_nil
  end
end

# The 'req/ip' discriminator returns nil (not counted) for asset requests. Call
# it directly so the examples need neither a cache store nor a compiled asset.
RSpec.describe "Rack::Attack 'req/ip' asset exclusion" do
  def discriminator_for(path)
    env = Rack::MockRequest.env_for(path, 'REMOTE_ADDR' => '203.0.113.7')
    Rack::Attack.throttles['req/ip'].block.call(Rack::Attack::Request.new(env))
  end

  it 'does not count Sprockets asset requests, including the esbuild seat map editor bundle' do
    expect(discriminator_for('/tickets/assets/seat_map_editor-abc123.js')).to be_nil
  end

  it 'does not count favicon requests' do
    expect(discriminator_for('/favicon.ico')).to be_nil
  end

  it 'counts page requests by client IP' do
    expect(discriminator_for('/tickets/admin/theaters')).to eq('203.0.113.7')
  end

  it 'counts requests under the retired Webpacker /packs prefix like any other page' do
    expect(discriminator_for('/tickets/packs/js/application-abc123.js')).to eq('203.0.113.7')
  end
end
