require 'rails_helper'
require Rails.root.join('spec/support/shared_examples/datatable_row_id')

RSpec.describe Admin::UsersController, type: :controller do
  render_views
  include DatatableRowIdParams

  let(:admin_user) { FactoryBot.create(:admin_user) }
  let!(:open_theater) { FactoryBot.create(:theater, name: 'Open House') }
  let!(:other_theater) { FactoryBot.create(:theater, name: 'Other House') }
  let!(:dark_theater) { FactoryBot.create(:theater, name: 'Dark House', status: Theater::INACTIVE) }
  let(:user) { FactoryBot.create(:user, theaters: [open_theater, dark_theater]) }

  before do
    allow(controller).to receive(:current_user).and_return(admin_user)
  end

  it 'lists only active theaters, even ones the user is linked to that are inactive' do
    get :edit, params: { id: user.id }

    options = Nokogiri::HTML(response.body).css('select[name="user[theater_ids][]"] option').map(&:text)
    expect(options).to include('Open House', 'Other House')
    expect(options).not_to include('Dark House')
  end

  it 'keeps links to inactive theaters when the form is saved' do
    patch :update, params: { id: user.id, user: { email: user.email, theater_ids: ['', other_theater.id.to_s] } }

    expect(user.reload.theaters).to contain_exactly(other_theater, dark_theater)
  end

  it 'lists a theater name containing markup as text' do
    FactoryBot.create(:user, :producer, theaters: [FactoryBot.create(:theater, name: 'Smith <b>& Sons</b>')])
    get :index, format: :json, params: datatable_row_id_params(%w[email privs])

    privs = response.parsed_body['data'].pluck('privs').join
    expect(privs).to include('Smith &lt;b&gt;&amp; Sons&lt;/b&gt;')
    expect(privs).not_to include('<b>')
  end

  it 'leaves theater links alone when the form sends none' do
    patch :update, params: { id: user.id, user: { email: 'renamed@example.com' } }

    expect(user.reload.theaters).to contain_exactly(open_theater, dark_theater)
  end

  describe 'the Role drop-down' do
    def flags(account)
      User.find(account.id).attributes.slice('is_administrator', 'is_box_office_user').values
    end

    def role_select
      Nokogiri::HTML(response.body).at_css('select[name="user[permission_level]"]')
    end

    it 'replaces the two role checkboxes on the new and edit forms' do
      get :new
      expect(role_select.css('option').map { |o| [o.text, o['value']] })
        .to eq([['Theater user', User::THEATERUSER], ['Box office user', User::BOXOFFICE],
                ['Administrator', User::ADMIN]])
      expect(response.body).not_to include('user[is_administrator]', 'user[is_box_office_user]')

      get :edit, params: { id: user.id }
      expect(role_select).to be_present
      expect(response.body).not_to include('user[is_administrator]', 'user[is_box_office_user]')
    end

    it 'has no blank choice and starts a new user as a theater user' do
      get :new

      expect(role_select.css('option').pluck('value')).not_to include('', nil)
      expect(role_select.at_css('option[selected]')['value']).to eq(User::THEATERUSER)
    end

    {
      producer: User::THEATERUSER, box_office: User::BOXOFFICE
    }.each do |trait, role|
      it "selects the current role of a #{trait} user" do
        get :edit, params: { id: FactoryBot.create(:user, trait).id }

        expect(role_select.at_css('option[selected]')['value']).to eq(role)
      end
    end

    it 'selects Administrator for an administrator' do
      get :edit, params: { id: FactoryBot.create(:admin_user).id }

      expect(role_select.at_css('option[selected]')['value']).to eq(User::ADMIN)
    end

    {
      User::ADMIN => [true, false], User::BOXOFFICE => [false, true], User::THEATERUSER => [false, false]
    }.each do |role, expected|
      it "creates a user as #{role}" do
        post :create, params: { user: { email: 'new.person@example.com', password: 'password',
                                        permission_level: role } }

        expect(flags(User.find_by!(email: 'new.person@example.com'))).to eq(expected)
      end

      it "changes a user to #{role}" do
        account = FactoryBot.create(:user, is_box_office_user: role != User::BOXOFFICE)

        patch :update, params: { id: account.id, user: { permission_level: role } }

        expect(response).to redirect_to(admin_users_path)
        expect(flags(account)).to eq(expected)
      end
    end

    it 'creates a theater user when no role is sent' do
      post :create, params: { user: { email: 'new.person@example.com', password: 'password' } }

      expect(flags(User.find_by!(email: 'new.person@example.com'))).to eq([false, false])
    end

    it 'keeps the role when the form sends none' do
      account = FactoryBot.create(:user, :box_office)

      patch :update, params: { id: account.id, user: { email: 'renamed.again@example.com' } }

      expect(flags(account)).to eq([false, true])
    end

    it 'shows the form again, with the role unchanged, for a value that is not a role' do
      account = FactoryBot.create(:user, :box_office)

      patch :update, params: { id: account.id, user: { permission_level: 'Owner' } }

      expect(response).to have_http_status(:ok)
      expect(response.body).to include('is not a role')
      expect(flags(account)).to eq([false, true])
    end

    it 'lets the Role choice decide when flag fields are sent with it' do
      account = FactoryBot.create(:user, :box_office)

      patch :update, params: { id: account.id, user: { permission_level: User::THEATERUSER,
                                                       is_administrator: '1', is_box_office_user: '1' } }

      expect(flags(account)).to eq([false, false])
    end

    context 'when a request sends the flag fields instead of a role' do
      it 'saves Administrator when both are set, on create' do
        post :create, params: { user: { email: 'new.person@example.com', password: 'password',
                                        is_administrator: '1', is_box_office_user: '1' } }

        expect(flags(User.find_by!(email: 'new.person@example.com'))).to eq([true, false])
      end

      it 'saves Administrator when both are set, on update' do
        patch :update, params: { id: user.id, user: { is_administrator: '1', is_box_office_user: '1' } }

        expect(flags(user)).to eq([true, false])
      end

      it 'saves Administrator when the administrator flag is added to a box office user' do
        account = FactoryBot.create(:user, :box_office)

        patch :update, params: { id: account.id, user: { is_administrator: '1' } }

        expect(flags(account)).to eq([true, false])
      end

      it 'saves Box Office when the box office flag is added to a theater user' do
        patch :update, params: { id: user.id, user: { is_administrator: '0', is_box_office_user: '1' } }

        expect(flags(user)).to eq([false, true])
      end

      it 'keeps an administrator when only the box office flag is sent, cleared' do
        account = FactoryBot.create(:admin_user)

        patch :update, params: { id: account.id, user: { is_box_office_user: '0' } }

        expect(flags(account)).to eq([true, false])
      end

      it 'keeps a box office user when only the administrator flag is sent, cleared' do
        account = FactoryBot.create(:user, :box_office)

        patch :update, params: { id: account.id, user: { is_administrator: '0' } }

        expect(flags(account)).to eq([false, true])
      end

      it 'saves Box Office when only the box office flag is sent for a theater user' do
        patch :update, params: { id: user.id, user: { is_box_office_user: '1' } }

        expect(flags(user)).to eq([false, true])
      end

      it 'saves a theater user when both are cleared' do
        account = FactoryBot.create(:admin_user)

        patch :update, params: { id: account.id, user: { is_administrator: '0', is_box_office_user: '0' } }

        expect(flags(account)).to eq([false, false])
      end
    end

    it 'refuses a role change from someone who is not an administrator' do
      account = FactoryBot.create(:user, :producer)
      allow(controller).to receive(:current_user).and_return(FactoryBot.create(:user, :box_office))

      patch :update, params: { id: account.id, user: { permission_level: User::ADMIN } }
      post :create, params: { user: { email: 'new.person@example.com', password: 'password',
                                      permission_level: User::ADMIN } }

      expect(flags(account)).to eq([false, false])
      expect(User.find_by(email: 'new.person@example.com')).to be_nil
    end
  end
end
