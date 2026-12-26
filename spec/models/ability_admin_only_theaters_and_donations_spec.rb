require 'rails_helper'

RSpec.describe Ability, 'deleting theaters and refunding donations' do
  let(:admin) { FactoryBot.create(:admin_user).ability }
  let(:box_office) { FactoryBot.create(:user, is_box_office_user: true).ability }

  it 'grants both to administrators' do
    expect(admin.can?(:destroy, Theater.new)).to be true
    expect(admin.can?(:refund, DonationOrder.new)).to be true
  end

  it 'leaves box office users the rest of theater management' do
    expect(box_office.can?(:destroy, Theater.new)).to be false
    expect(%i[read create update].all? { |action| box_office.can?(action, Theater.new) }).to be true
  end

  it 'leaves box office users every other refund and the rest of donation management' do
    expect(box_office.can?(:refund, DonationOrder)).to be false
    expect(box_office.can?(:refund, DonationOrder.new)).to be false
    refundable = [TicketOrder, TicketOrder.new, FlexPassOrder.new, MembershipOrder.new]
    expect(refundable.all? { |order| box_office.can?(:refund, order) }).to be true
    expect(%i[read create update cancel].all? { |action| box_office.can?(action, DonationOrder.new) }).to be true
  end
end
