require 'rails_helper'

RSpec.describe Ability, 'fulfill_without_printing on orders' do
  it 'grants Fulfill without printing to whoever may fulfill an order' do
    [FactoryBot.create(:user, is_box_office_user: true), FactoryBot.create(:admin_user)].each do |user|
      expect(user.ability.can?(:fulfill, Order)).to be true
      expect(user.ability.can?(:fulfill_without_printing, Order)).to be true
      expect(user.ability.can?(:fulfill_without_printing, TicketOrder)).to be true
    end
  end

  it 'refuses it to a theater user, who may not fulfill' do
    ability = FactoryBot.create(:user, theaters: [FactoryBot.create(:theater)]).ability

    expect(ability.can?(:fulfill, Order)).to be false
    expect(ability.can?(:fulfill_without_printing, Order)).to be false
    expect(ability.can?(:fulfill_without_printing, TicketOrder)).to be false
  end

  it 'refuses anonymous users' do
    expect(Ability.new(nil).can?(:fulfill_without_printing, TicketOrder)).to be false
  end
end
