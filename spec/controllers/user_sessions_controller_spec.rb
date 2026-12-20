require 'rails_helper'

# UserSessionsController#destroy is the representative caller of
# ApplicationController#redirect_back_or_default, which redirects to
# session[:return_to] (stored by #require_login as a path) or the default.
RSpec.describe UserSessionsController, type: :controller do
  let(:user) { FactoryBot.create(:user) }

  before do
    activate_authlogic
    UserSession.create(user)
  end

  describe 'DELETE #destroy' do
    it 'returns to the stored path and clears it' do
      session[:return_to] = '/current_user/account?tab=orders'

      delete :destroy

      expect(response).to redirect_to('http://test.host/current_user/account?tab=orders')
      expect(session[:return_to]).to be_nil
      expect(flash[:notice]).to eq('Logout successful!')
    end

    it 'goes to the login page when nothing is stored' do
      delete :destroy

      expect(response).to redirect_to(new_user_session_url)
    end

    it 'returns to a full URL stored on this host by a session from before the switch to paths' do
      session[:return_to] = 'http://test.host/current_user/account'

      delete :destroy

      expect(response).to redirect_to('http://test.host/current_user/account')
    end

    it 'ignores a stored URL on another host, goes to the login page and clears it' do
      session[:return_to] = 'https://evil.example.com/phish'

      delete :destroy

      expect(response).to redirect_to(new_user_session_url)
      expect(session[:return_to]).to be_nil
    end
  end
end
