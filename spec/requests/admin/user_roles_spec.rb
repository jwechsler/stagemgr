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

  describe 'the Associated Theaters list' do
    def theaters_box(account)
      get edit_admin_user_path(account)
      Nokogiri::HTML(response.body).at_css('[data-theater-user-only]')
    end

    before { log_in(FactoryBot.create(:admin_user)) }

    it 'is shown and enabled for a theater user' do
      box = theaters_box(FactoryBot.create(:user, :producer))

      expect(box['class'].to_s).not_to include('hide')
      expect(box.at_css('select')['disabled']).to be_nil
    end

    it 'is hidden and disabled for box office users and administrators' do
      [FactoryBot.create(:user, :box_office), FactoryBot.create(:admin_user)].each do |account|
        box = theaters_box(account)

        expect(box['class']).to include('hide')
        expect(box.at_css('select')['disabled']).to be_present
      end
    end

    it 'keeps the theater links of a user saved as box office without the list' do
      account = FactoryBot.create(:user, :producer)
      theater = FactoryBot.create(:theater)
      account.theaters << theater

      patch admin_user_path(account), params: { user: { permission_level: User::BOXOFFICE } }

      expect(account.reload.theaters).to include(theater)
    end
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
