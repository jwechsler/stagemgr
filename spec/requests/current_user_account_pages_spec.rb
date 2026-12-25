require 'rails_helper'

# The home page and My Account are the whole of the current_user namespace:
# every login can open them, and a visitor who is not logged in is sent to
# the login page.
RSpec.describe 'My Account pages', type: :request do
  let(:theater) { FactoryBot.create(:theater) }

  def log_in(user)
    post user_session_path, params: { user_session: { email: user.email, password: 'password' } }
  end

  shared_examples 'an account holder' do
    before { log_in(user) }

    it 'opens the home page' do
      get root_path

      expect(response).to have_http_status(:ok)
    end

    it 'opens the account page, which is the same page as home' do
      get current_user_account_path

      expect(response).to have_http_status(:ok)
      expect(controller).to be_a(CurrentUser::AccountsController)
      expect(controller.action_name).to eq('show')
    end

    it 'opens the edit form, which posts back to the account' do
      get edit_current_user_account_path

      expect(response).to have_http_status(:ok)
      expect(response.body).to include('Edit My Account', %(action="#{current_user_account_path}"))
    end

    it 'saves a new email address and returns to the account page' do
      patch current_user_account_path, params: { user: { email: 'renamed@example.com' } }

      expect(response).to redirect_to(current_user_account_url)
      expect(user.reload.email).to eq('renamed@example.com')
    end
  end

  context 'when a Producer' do
    let(:user) { FactoryBot.create(:user, :producer, theaters: [theater]) }

    it_behaves_like 'an account holder'
  end

  context 'when a Box Office user' do
    let(:user) { FactoryBot.create(:user, :box_office, theaters: [theater]) }

    it_behaves_like 'an account holder'
  end

  context 'when an Administrator' do
    let(:user) { FactoryBot.create(:admin_user, theaters: [theater]) }

    it_behaves_like 'an account holder'
  end

  context 'when not logged in' do
    it 'sends the home page, the account page and the edit form to the login page' do
      [root_path, current_user_account_path, edit_current_user_account_path].each do |path|
        get path

        expect(response).to redirect_to(new_user_session_url), path
      end
    end

    it 'does not accept an update' do
      user = FactoryBot.create(:user, :producer, theaters: [theater])

      patch current_user_account_path, params: { user: { email: 'renamed@example.com' } }

      expect(response).to redirect_to(new_user_session_url)
      expect(user.reload.email).not_to eq('renamed@example.com')
    end
  end
end
