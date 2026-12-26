require 'rails_helper'

# The Cancel Order link under a ticket order's page is shown to the users who
# may cancel this order.
RSpec.describe 'admin/ticket_orders/show', type: :view do
  let(:order) { FactoryBot.create(:ticket_order, :for_a_single_ticket, status: status) }
  let(:theater) { order.performance.production.theater }
  let(:users) do
    { box_office: FactoryBot.create(:user, :box_office),
      administrator: FactoryBot.create(:admin_user),
      theater_user: FactoryBot.create(:user, :producer, theaters: [theater]) }
  end

  def cancel_links_for(persona)
    user = users.fetch(persona)
    ability = Ability.new(user)
    allow(view).to receive(:can?) { |action, subject| ability.can?(action, subject) }
    view.define_singleton_method(:current_user) { user }
    assign(:ticket_order, order)
    # The order's detail table is drawn by its own partial, which is not what
    # these examples are about.
    stub_template 'admin/ticket_orders/_detail.html.haml' => ''
    render
    Nokogiri::HTML(rendered).css('a').select { |node| node.text.squish == 'Cancel Order' }.pluck('href')
  end

  context 'when the order is held' do
    let(:status) { Order::HOLD }

    %i[box_office administrator].each do |persona|
      it "has Cancel Order for #{persona}" do
        expect(cancel_links_for(persona)).to eq(["/admin/orders/#{order.id}/cancel"])
      end
    end

    it 'has no Cancel Order for a theater user of its theater' do
      expect(cancel_links_for(:theater_user)).to be_empty
    end
  end

  context 'when the order is processed' do
    let(:status) { Order::PROCESSED }

    %i[box_office administrator theater_user].each do |persona|
      it "has no Cancel Order for #{persona}" do
        expect(cancel_links_for(persona)).to be_empty
      end
    end
  end
end
