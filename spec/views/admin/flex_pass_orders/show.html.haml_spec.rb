require 'rails_helper'

# The links under a flex pass order: each is shown to the users who may do
# that to this order.
RSpec.describe 'admin/flex_pass_orders/show', type: :view do
  let(:order) { FactoryBot.create(:flex_pass_order, status: Order::PROCESSED) }
  let(:users) do
    { box_office: FactoryBot.create(:user, :box_office),
      administrator: FactoryBot.create(:admin_user),
      theater_user: FactoryBot.create(:user, :producer) }
  end

  def links_for(persona)
    user = users.fetch(persona)
    ability = Ability.new(user)
    allow(view).to receive(:can?) { |action, subject| ability.can?(action, subject) }
    view.define_singleton_method(:current_user) { user }
    assign(:flex_pass_order, order)
    render
    Nokogiri::HTML(rendered).css('a').to_h { |node| [node.text.squish, node['href']] }
  end

  it 'is an order that can be fulfilled' do
    expect(order).to be_fulfillable
  end

  %i[box_office administrator].each do |persona|
    it "has Fulfill Order and Cancel Order for #{persona}" do
      expect(links_for(persona)).to include('Fulfill Order' => "/admin/orders/#{order.id}/fulfill",
                                            'Cancel Order' => "/admin/orders/#{order.id}/cancel")
    end
  end

  it 'has neither link for a theater user' do
    expect(links_for(:theater_user).keys).not_to include('Fulfill Order', 'Cancel Order')
  end
end
