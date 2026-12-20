require 'rails_helper'

# The login round trip through session[:return_to]: #require_login stores
# the requested path (not a full URL) and a successful login returns to it,
# clearing it so a later redirect_back_or_default caller does not reuse it.
RSpec.describe 'Login return_to round trip', type: :request do
  let(:user) { FactoryBot.create(:user) }
  let(:credentials) { { user_session: { email: user.email, password: 'password' } } }

  it 'returns to the requested page after login and clears the stored path' do
    get current_user_account_path(tab: 'orders')

    expect(response).to redirect_to(new_user_session_path)
    expect(session[:return_to]).to eq('/current_user/account?tab=orders')

    post user_session_path, params: credentials
    expect(response).to redirect_to('http://www.example.com/current_user/account?tab=orders')
    expect(session[:return_to]).to be_nil

    delete '/logout'
    expect(response).to redirect_to(new_user_session_url)
  end

  it 'goes to the root URL when login was not prompted by another page' do
    post user_session_path, params: credentials

    expect(response).to redirect_to(root_url)
  end

  it 'keeps the stored path through a failed login attempt' do
    get current_user_account_path(tab: 'orders')

    post user_session_path, params: { user_session: { email: user.email, password: 'wrong' } }
    expect(session[:return_to]).to eq('/current_user/account?tab=orders')

    post user_session_path, params: credentials
    expect(response).to redirect_to('http://www.example.com/current_user/account?tab=orders')
  end

  context 'when a logged-out visitor asks for an admin page' do
    let(:user) { FactoryBot.create(:admin_user) }

    it 'returns to the admin page after login' do
      get admin_orders_path(status: 'PROCESSED')

      expect(response).to redirect_to(login_path)
      expect(session[:return_to]).to eq('/admin/orders?status=PROCESSED')

      post user_session_path, params: credentials
      expect(response).to redirect_to('http://www.example.com/admin/orders?status=PROCESSED')
    end

    it 'does not remember a JSON request' do
      get admin_orders_path(format: :json)

      expect(session[:return_to]).to be_nil
    end

    it 'does not remember a form post' do
      post '/admin/orders/fulfill_selected'

      expect(session[:return_to]).to be_nil
    end
  end
end
