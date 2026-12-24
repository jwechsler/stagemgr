require 'rails_helper'
require Rails.root.join('spec/support/request_login')

# Only an administrator sets a user's role. Role fields posted by anyone else,
# to any page that saves a user, change nothing.
RSpec.describe 'Who may set a user role', type: :request do
  include RequestLogin

  before do
    allow(ExceptionNotifier).to receive(:notify_exception)
    Theater.default_theater || FactoryBot.create(:theater, theater_class: Theater::DEFAULT)
  end

  let(:theater) { FactoryBot.create(:theater) }
  let!(:target) { FactoryBot.create(:user, :producer, theaters: [theater]) }

  def flags(account)
    User.where(id: account.id).pick(:is_administrator, :is_box_office_user)
  end

  role_bodies = {
    'a Role choice' => { permission_level: User::ADMIN },
    'the administrator flag' => { is_administrator: '1' },
    'both flags' => { is_administrator: '1', is_box_office_user: '1' },
    'a Role choice and both flags' => { permission_level: User::ADMIN, is_administrator: '1', is_box_office_user: '1' },
    'a value for the unused role column' => { role: User::ADMIN }
  }.freeze

  { 'a box office user' => :box_office, 'a theater user' => :producer }.each do |who, trait|
    context "when #{who} is logged in" do
      let(:actor) { FactoryBot.create(:user, trait, theaters: [theater]) }
      let!(:before_flags) { flags(actor) }

      before { log_in(actor) }

      role_bodies.each do |what, body|
        it "changes no role when #{what} is posted for another user" do
          patch admin_user_path(target), params: { user: body }
          put admin_user_path(target), params: { user: body }

          expect(response).to be_redirect
          expect(flags(target)).to eq([false, false])
          expect(User.find(target.id).role).to be_nil
        end

        it "changes no role when #{what} is posted for their own user record" do
          patch admin_user_path(actor), params: { user: body }

          expect(flags(actor)).to eq(before_flags)
        end

        it "creates no user when #{what} is posted for a new user" do
          expect do
            post admin_users_path, params: { user: body.merge(email: 'someone.new@example.com', password: 'password') }
          end.not_to change(User, :count)
        end

        it "keeps their role when #{what} is posted to My Account" do
          patch current_user_account_path, params: { user: body }
          patch current_user_account_path, params: body
          patch current_user_account_path, params: { user: body.merge(email: 'renamed.me@example.com') }

          expect(User.find(actor.id).email).to eq('renamed.me@example.com')
          expect(flags(actor)).to eq(before_flags)
          expect(User.find(actor.id).role).to be_nil
        end
      end

      it 'is not shown the user forms' do
        [new_admin_user_path, edit_admin_user_path(target), edit_admin_user_path(actor)].each do |path|
          get path

          expect(response).to be_redirect
          expect(response.body).not_to include('user[permission_level]')
        end
      end

      it 'has no Role field on My Account' do
        get edit_current_user_account_path

        expect(response).to have_http_status(:ok)
        expect(response.body).not_to include('permission_level', 'is_administrator', 'is_box_office_user')
      end
    end
  end

  context 'when nobody is logged in' do
    it 'changes no role and creates no user' do
      expect do
        patch admin_user_path(target), params: { user: { permission_level: User::ADMIN } }
        post admin_users_path, params: { user: { email: 'someone.new@example.com', password: 'password',
                                                 permission_level: User::ADMIN } }
        patch current_user_account_path, params: { user: { permission_level: User::ADMIN } }
      end.not_to change(User, :count)

      expect(flags(target)).to eq([false, false])
    end
  end

  context 'when an administrator is logged in' do
    let(:administrator) { FactoryBot.create(:admin_user) }

    before { log_in(administrator) }

    {
      User::ADMIN => [true, false], User::BOXOFFICE => [false, true], User::THEATERUSER => [false, false]
    }.each do |role, expected|
      it "saves #{role} from the form and shows it as the current role afterwards" do
        account = FactoryBot.create(:user, is_box_office_user: role != User::BOXOFFICE)

        patch admin_user_path(account), params: { user: { email: account.email, permission_level: role } }
        expect(response).to redirect_to(admin_users_path)
        expect(flags(account)).to eq(expected)

        get edit_admin_user_path(account)
        selected = Nokogiri::HTML(response.body).css('select[name="user[permission_level]"] option[selected]')
        expect(selected.pluck('value')).to eq([role])
      end
    end

    it 'cannot change their own role from My Account' do
      patch current_user_account_path, params: { user: { permission_level: User::THEATERUSER, is_administrator: '0' } }

      expect(flags(administrator)).to eq([true, false])
    end

    it 'never stores both flags, whatever mix of role fields is posted' do
      values = [nil, '0', '1']
      roles = [nil, *User::ROLES]
      accounts = { admin: FactoryBot.create(:admin_user), box_office: FactoryBot.create(:user, :box_office),
                   producer: FactoryBot.create(:user, :producer) }

      accounts.each_value do |account|
        values.product(values, roles).each do |administrator, box_office, role|
          body = { email: account.email, is_administrator: administrator, is_box_office_user: box_office,
                   permission_level: role }.compact
          patch admin_user_path(account), params: { user: body }

          stored = flags(account)
          expect(stored).not_to eq([true, true]), "both flags stored after #{body.inspect}"
          expect(User.find(account.id).permission_level).to eq(role) if role
        end
      end
    end
  end
end
