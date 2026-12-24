require 'rails_helper'
require Rails.root.join('spec/support/request_login')

# A user has one role, chosen on the user form's Role drop-down.
RSpec.describe 'User roles', type: :request do
  include RequestLogin

  before do
    allow(ExceptionNotifier).to receive(:notify_exception)
    Theater.default_theater || FactoryBot.create(:theater, theater_class: Theater::DEFAULT)
  end

  def flags(account)
    User.find(account.id).attributes.slice('is_administrator', 'is_box_office_user').values
  end

  it 'lets an administrator change a role through the form' do
    account = FactoryBot.create(:user, :producer)
    log_in(FactoryBot.create(:admin_user))

    get edit_admin_user_path(account)
    expect(response.body).to include('user[permission_level]', 'Theater user', 'Box office user', 'Administrator')

    patch admin_user_path(account), params: { user: { permission_level: User::BOXOFFICE } }

    expect(response).to redirect_to(admin_users_path)
    expect(flags(account)).to eq([false, true])
  end

  it 'gives the new role its pages at the next request' do
    account = FactoryBot.create(:user, :box_office)
    account.update!(permission_level: User::ADMIN)

    log_in(account)
    get admin_users_path

    expect(response).to have_http_status(:ok)
  end

  context 'with a record that already carries both flags' do
    let(:account) do
      FactoryBot.create(:user).tap { |u| u.update_columns(is_administrator: true, is_box_office_user: true) }
    end

    it 'logs in and works as box office' do
      log_in(account)
      expect(response).to be_redirect
      expect(flash[:alert]).to be_nil

      get admin_system_options_path
      expect(response).to have_http_status(:ok)

      get admin_users_path
      expect(response).to be_redirect
      expect(flags(account)).to eq([true, true])
    end

    it 'shows as Box office user on the form and is saved with one role' do
      log_in(FactoryBot.create(:admin_user))

      get edit_admin_user_path(account)
      selected = Nokogiri::HTML(response.body).at_css('select[name="user[permission_level]"] option[selected]')
      expect(selected['value']).to eq(User::BOXOFFICE)

      patch admin_user_path(account), params: { user: { email: account.email, permission_level: User::BOXOFFICE } }

      expect(flags(account)).to eq([false, true])
    end
  end
end
