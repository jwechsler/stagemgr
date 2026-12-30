require 'rails_helper'

RSpec.describe 'The browser policy and its reports', type: :request do
  let(:sample) do
    { 'csp-report' => { 'document-uri' => 'https://www.example.org/tickets/t/SECRET-CODE?x=1',
                        'effective-directive' => 'script-src-elem', 'blocked-uri' => 'https://cdn.example.net/a.js' } }
  end

  before { allow(NoticeLog).to receive(:write) }

  around do |example|
    store = Rack::Attack.cache.store
    enabled = Rack::Attack.enabled
    Rack::Attack.cache.store = ActiveSupport::Cache::MemoryStore.new
    example.run
  ensure
    Rack::Attack.cache.store = store
    Rack::Attack.enabled = enabled
  end

  def send_report(body = sample.to_json)
    post '/policy_reports', params: body, headers: { 'CONTENT_TYPE' => 'application/csp-report' }
  end

  def policy_header
    response.headers['Content-Security-Policy-Report-Only']
  end

  it 'is sent as report-only on a public page and an admin page' do
    get box_office_productions_path
    public_policy = policy_header
    admin = FactoryBot.create(:user, is_administrator: true)
    post '/user_session', params: { user_session: { email: admin.email, password: 'password' } }
    get '/admin/venues'

    expect(response).to have_http_status(:ok)
    expect([public_policy, policy_header]).to all(
      include("default-src 'self'", "script-src 'self' 'unsafe-inline'", "object-src 'none'", 'report-uri /policy_reports')
    )
    expect(response.headers).not_to include('Content-Security-Policy')
  end

  it 'names the report address under the mount point' do
    original = Rails.application.config.relative_url_root
    Rails.application.config.relative_url_root = '/tickets'
    get box_office_productions_path

    expect(policy_header).to include('report-uri /tickets/policy_reports')
  ensure
    Rails.application.config.relative_url_root = original
  end

  it 'takes a report without a session or a token and starts no session' do
    send_report

    expect(response).to have_http_status(:no_content)
    expect(response.headers['Set-Cookie']).to be_blank
    expect(NoticeLog).to have_received(:write)
      .with('policy-reports', hash_including(source: 'https://cdn.example.net', page: 'https://www.example.org/tickets/t/…'))
  end

  it 'refuses an oversized report and one it cannot read' do
    send_report('x' * 10_241)
    expect(response).to have_http_status(413)
    send_report('not json')
    expect(response).to have_http_status(:bad_request)
    expect(NoticeLog).not_to have_received(:write)
  end

  it 'accepts reports past 60 a minute without writing them down' do
    allow(Time).to receive(:now).and_return(Time.zone.at(1_800_000_000).to_time)
    61.times { send_report }

    expect(response).to have_http_status(:no_content)
    expect(NoticeLog).to have_received(:write).exactly(60).times
  end

  it 'does not count toward the visitors limit' do
    env = Rack::MockRequest.env_for('/policy_reports', 'SCRIPT_NAME' => '/tickets', method: 'POST')
    expect(Rack::Attack.throttles['req/ip'].block.call(Rack::Attack::Request.new(env))).to be_nil
  end
end
