require 'rails_helper'

RSpec.describe Ability, 'locations and visit blocks' do
  %i[read create update].each do |action|
    it "grants administrators #{action} on locations" do
      expect(FactoryBot.create(:admin_user).ability.can?(action, Location)).to be true
    end

    it "grants box office users #{action} on locations" do
      expect(FactoryBot.create(:user, is_box_office_user: true).ability.can?(action, Location)).to be true
    end
  end

  it 'grants nobody the deletion of a location' do
    expect(FactoryBot.create(:admin_user).ability.can?(:destroy, Location)).to be false
    expect(FactoryBot.create(:user, is_box_office_user: true).ability.can?(:destroy, Location)).to be false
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
