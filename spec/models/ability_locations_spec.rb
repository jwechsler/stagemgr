require 'rails_helper'

RSpec.describe Ability, 'locations, venues, visit blocks and scanner devices' do
  [Location, Venue].each do |model|
    %i[read create update].each do |action|
      it "grants administrators #{action} on #{model.name.downcase.pluralize}" do
        expect(FactoryBot.create(:admin_user).ability.can?(action, model)).to be true
      end
    end

    it "grants box office users read on #{model.name.downcase.pluralize}" do
      expect(FactoryBot.create(:user, is_box_office_user: true).ability.can?(:read, model)).to be true
    end

    %i[create new update edit].each do |action|
      it "denies box office users #{action} on #{model.name.downcase.pluralize}" do
        expect(FactoryBot.create(:user, is_box_office_user: true).ability.can?(action, model)).to be false
      end
    end

    it "grants nobody the deletion of a #{model.name.downcase}" do
      expect(FactoryBot.create(:admin_user).ability.can?(:destroy, model)).to be false
      expect(FactoryBot.create(:user, is_box_office_user: true).ability.can?(:destroy, model)).to be false
    end

    it "grants theater users nothing on #{model.name.downcase.pluralize}" do
      ability = FactoryBot.create(:user).ability

      %i[read create update].each do |action|
        expect(ability.can?(action, model)).to be(false), "expected a theater user not to #{action} a #{model}"
      end
    end
  end

  describe 'scanner devices' do
    let(:granted) { %i[read create pair revoke] }

    it 'grants box office users read, create, pair and revoke' do
      ability = FactoryBot.create(:user, is_box_office_user: true).ability

      granted.each do |action|
        expect(ability.can?(action, ScannerDevice)).to be(true), "expected box office to #{action} a ScannerDevice"
      end
    end

    it 'grants administrators read, create, pair and revoke' do
      ability = FactoryBot.create(:admin_user).ability

      granted.each do |action|
        expect(ability.can?(action, ScannerDevice)).to be(true), "expected admin to #{action} a ScannerDevice"
      end
    end

    it 'grants nobody update or destroy, so devices stay for the scan log' do
      [FactoryBot.create(:admin_user), FactoryBot.create(:user, is_box_office_user: true)].each do |user|
        expect(user.ability.can?(:update, ScannerDevice)).to be false
        expect(user.ability.can?(:destroy, ScannerDevice)).to be false
      end
    end

    it 'grants theater users and anonymous users nothing' do
      [FactoryBot.create(:user).ability, Ability.new(nil)].each do |ability|
        granted.each { |action| expect(ability.can?(action, ScannerDevice)).to be false }
      end
    end
  end

  it 'grants administrators every action on visit blocks' do
    ability = FactoryBot.create(:admin_user).ability

    %i[read create update destroy].each do |action|
      expect(ability.can?(action, VisitBlock)).to be(true), "expected admin to #{action} a VisitBlock"
    end
  end

  it 'grants box office users every action on visit blocks' do
    ability = FactoryBot.create(:user, is_box_office_user: true).ability

    %i[read create update destroy].each do |action|
      expect(ability.can?(action, VisitBlock)).to be(true), "expected box office to #{action} a VisitBlock"
    end
  end

  it 'grants theater users nothing on locations or visit blocks' do
    ability = FactoryBot.create(:user).ability

    expect(ability.can?(:read, Location)).to be false
    expect(ability.can?(:update, Location)).to be false
    expect(ability.can?(:read, VisitBlock)).to be false
    expect(ability.can?(:update, VisitBlock)).to be false
  end

  it 'denies anonymous users' do
    ability = Ability.new(nil)

    expect(ability.can?(:read, Location)).to be false
    expect(ability.can?(:read, VisitBlock)).to be false
  end
end
