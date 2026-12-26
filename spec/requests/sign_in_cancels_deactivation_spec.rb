require 'rails_helper'

RSpec.describe 'Signing in to an account due for deactivation', type: :request do
  it 'cancels the deactivation' do
    user = FactoryBot.create(:user)
    user.update_columns(current_login_at: 1.year.ago, last_request_at: 1.year.ago, created_at: 2.years.ago,
                        deactivates_on: Date.current)

    post user_session_path, params: { user_session: { email: user.email, password: 'password' } }

    expect(user.reload.deactivates_on).to be_nil
    expect(User.due_for_deactivation).not_to include(user)
  end
end
