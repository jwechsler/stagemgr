require 'rails_helper'

# The login round trip through session[:return_to]: #require_login stores
# the requested path (not a full URL); login itself always goes to the root
# URL; the stored path is used by the next redirect_back_or_default caller,
# such as logout.
RSpec.describe 'Login return_to round trip', type: :request do
  let(:user) { FactoryBot.create(:user) }

  it 'stores the requested path, logs in to the root URL and returns to the path on logout' do
    get current_user_account_path(tab: 'orders')

    expect(response).to redirect_to(new_user_session_path)
    expect(session[:return_to]).to eq('/current_user/account?tab=orders')

    post user_session_path, params: { user_session: { email: user.email, password: 'password' } }
    expect(response).to redirect_to(root_url)

    delete '/logout'
    expect(response).to redirect_to('http://www.example.com/current_user/account?tab=orders')
    expect(session[:return_to]).to be_nil
  end
end
