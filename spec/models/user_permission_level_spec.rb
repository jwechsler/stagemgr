require 'rails_helper'

RSpec.describe User, '#permission_level' do
  it 'labels administrators' do
    expect(FactoryBot.create(:admin_user).permission_level).to eq(User::ADMIN)
  end

  it 'labels box office users' do
    user = FactoryBot.create(:user, is_box_office_user: true)

    expect(user.permission_level).to eq(User::BOXOFFICE)
  end

  it 'labels users with neither flag as producers' do
    expect(FactoryBot.create(:user).permission_level).to eq(User::THEATERUSER)
  end

  # No record is saved with both flags any more; one that carries both anyway
  # reads as Box Office, in the label and in Ability alike.
  it 'reports Box Office for a record carrying both flags, matching Ability' do
    user = FactoryBot.create(:user)
    user.update_columns(is_administrator: true, is_box_office_user: true)

    expect(user.permission_level).to eq(User::BOXOFFICE)
    expect(user.is_theater_user?).to be false
    expect(user.ability.can?(:manage, DefaultTicketClass)).to be false
    expect(user.ability.can?(:manage, TicketClass)).to be true
  end

  describe 'assigning a role' do
    {
      User::ADMIN => [true, false], User::BOXOFFICE => [false, true], User::THEATERUSER => [false, false]
    }.each do |role, (administrator, box_office)|
      it "sets the two flags for #{role}" do
        user = FactoryBot.build(:user, is_administrator: !administrator, is_box_office_user: !box_office)

        user.permission_level = role

        expect(user).to be_valid
        expect([user.is_administrator, user.is_box_office_user]).to eq([administrator, box_office])
        expect(user.permission_level).to eq(role)
      end
    end

    it 'moves a saved user from one role to another' do
      user = FactoryBot.create(:user, :box_office)

      user.update!(permission_level: User::ADMIN)

      expect(user.reload.attributes.slice('is_administrator', 'is_box_office_user'))
        .to eq('is_administrator' => true, 'is_box_office_user' => false)
      expect(User.find(user.id).ability.can?(:manage, DefaultTicketClass)).to be true
    end

    it 'refuses a value that is not a role and leaves the flags alone' do
      user = FactoryBot.create(:user, :box_office)

      ['', nil, 'Owner', 'admin'].each do |value|
        user.permission_level = value

        expect(user).not_to be_valid
        expect(user.errors[:permission_level]).to eq(['is not a role'])
        expect(user.permission_level).to eq(User::BOXOFFICE)
      end
    end

    it 'leaves the unused role column alone' do
      user = FactoryBot.create(:user)

      user.update!(permission_level: User::ADMIN)

      expect(user.reload.role).to be_nil
    end

    it 'offers the three roles on the form, each a known role' do
      expect(User::ROLE_CHOICES.keys).to eq(['Theater user', 'Box office user', 'Administrator'])
      expect(User::ROLE_CHOICES.values).to match_array(User::ROLES)
    end
  end

  describe 'one role per user' do
    it 'refuses a new user with both flags' do
      user = FactoryBot.build(:user, is_administrator: true, is_box_office_user: true)

      expect(user).not_to be_valid
      expect(user.errors[:permission_level].join).to include('one role')
    end

    it 'refuses adding the second flag to a saved user' do
      user = FactoryBot.create(:user, :box_office)

      expect(user.update(is_administrator: true)).to be false
      expect(user.reload.is_administrator).to be false
    end

    context 'with a record that already carries both flags' do
      let(:user) do
        FactoryBot.create(:user).tap { |u| u.update_columns(is_administrator: true, is_box_office_user: true) }
      end

      it 'still saves other changes, as a login does' do
        expect(user.update(login_count: 5, last_request_at: Time.current)).to be true
      end

      it 'can be changed to one role' do
        user.update!(permission_level: User::ADMIN)

        expect(user.reload.permission_level).to eq(User::ADMIN)
        expect(user.is_box_office_user).to be false
      end
    end
  end
end
