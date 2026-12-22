require 'rails_helper'

# My Account is self-service: a staff member changes their own email and
# password there, never their role, status or theaters.
RSpec.describe 'Updating my own account', type: :request do
  let(:own_theater) { FactoryBot.create(:theater) }
  let(:other_theater) { FactoryBot.create(:theater) }

  before { post user_session_path, params: { user_session: { email: user.email, password: 'password' } } }

  def privileges(account)
    account = User.find(account.id)
    { is_administrator: account.is_administrator?, is_box_office_user: account.is_box_office_user?,
      status: account.status, theater_ids: account.theater_ids }
  end

  shared_examples 'a self-service account' do |posted_flags|
    let(:privilege_params) { posted_flags.merge(status: User::INACTIVE, theater_ids: [other_theater.id.to_s]) }
    let(:original) do
      { is_administrator: user.is_administrator?, is_box_office_user: user.is_box_office_user?,
        status: User::ACTIVE, theater_ids: [own_theater.id] }
    end

    it 'ignores role, status and theater fields' do
      expect(privileges(user)).to eq(original)

      patch current_user_account_path, params: { user: privilege_params }

      expect(privileges(user)).to eq(original)
    end

    it 'ignores them alongside an email and password change, which is saved' do
      patch current_user_account_path,
            params: { user: privilege_params.merge(email: 'changed@example.com', password: 'new-password') }

      expect(response).to redirect_to(current_user_account_url)
      expect(flash[:notice]).to eq('Account updated!')
      expect(user.reload.email).to eq('changed@example.com')
      expect(user.valid_password?('new-password')).to be true
      expect(privileges(user)).to eq(original)
    end
  end

  context 'when a Producer' do
    let(:user) { FactoryBot.create(:user, theaters: [own_theater]) }

    it_behaves_like 'a self-service account', { is_administrator: '1', is_box_office_user: '1' }
  end

  context 'when a Box Office user' do
    let(:user) { FactoryBot.create(:user, is_box_office_user: 1, theaters: [own_theater]) }

    it_behaves_like 'a self-service account', { is_administrator: '1', is_box_office_user: '0' }
  end

  context 'when an Administrator' do
    let(:user) { FactoryBot.create(:admin_user, theaters: [own_theater]) }

    it_behaves_like 'a self-service account', { is_administrator: '1', is_box_office_user: '1' }
    it_behaves_like 'a self-service account', { is_administrator: '0', is_box_office_user: '1' }
  end
end
