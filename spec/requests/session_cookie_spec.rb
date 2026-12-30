require 'rails_helper'

RSpec.describe 'The session cookie', type: :request do
  let(:user) { FactoryBot.create(:user, is_administrator: true) }

  # Runs the app with the options the initializer produces for this setting.
  def use_setting(value)
    config = Rails.configuration.x.server_config
    original = config['https_only']
    config['https_only'] = value
    options = nil
    allow(Rails.application.config).to receive(:session_store) { |_store, **given| options = given }
    load Rails.root.join('config/initializers/session_store.rb').to_s
    session_middleware.instance_variable_get(:@default_options).merge!(options.slice(:secure, :same_site))
  ensure
    config['https_only'] = original
  end

  def session_middleware
    app = Rails.application.app
    app = app.instance_variable_get(:@app) until app.is_a?(ActionDispatch::Session::CookieStore)
    app
  end

  around do |example|
    options = session_middleware.instance_variable_get(:@default_options)
    original = options.dup
    example.run
  ensure
    options.replace(original)
  end

  def sign_in
    post '/user_session', params: { user_session: { email: user.email, password: 'password' } }
  end

  def session_cookie
    Array(response.headers['Set-Cookie']).flat_map { |line| line.split("\n") }.grep(/\A_stagemgr_session=/).first
  end

  it 'works over plain HTTP while the setting is off' do
    use_setting(false)
    sign_in

    expect(session_cookie).to match(/httponly/i).and match(/samesite=lax/i)
    expect(session_cookie).not_to match(/secure/i)
  end

  it 'is sent over HTTPS only when the setting is on' do
    use_setting(true)
    https!
    sign_in
    expect(session_cookie).to match(/;\s*secure/i).and match(/httponly/i).and match(/samesite=lax/i)

    https!(false)
    reset!
    sign_in
    expect(session_cookie).to be_nil
  end

  it 'keeps an open session when the setting is turned on' do
    use_setting(false)
    https!
    sign_in
    use_setting(true)
    get '/admin/venues'

    expect(response).to have_http_status(:ok)
    expect(session_cookie).to match(/;\s*secure/i)
  end
end
