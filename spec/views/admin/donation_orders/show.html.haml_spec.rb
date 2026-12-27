require 'rails_helper'

# The links under a donation order: each is shown to the users who may do that
# to this order.
RSpec.describe 'admin/donation_orders/show', type: :view do
  let(:theater) { FactoryBot.create(:theater, accepts_donations: true) }
  let(:order) { FactoryBot.create(:donation_order, theater: theater, status: status) }
  let(:users) do
    { box_office: FactoryBot.create(:user, :box_office),
      administrator: FactoryBot.create(:admin_user),
      theater_user: FactoryBot.create(:user, :producer, theaters: [theater]) }
  end

  def links_for(persona)
    ability = Ability.new(users.fetch(persona))
    allow(view).to receive(:can?) { |action, subject| ability.can?(action, subject) }
    assign(:donation_order, order)
    render
    Nokogiri::HTML(rendered).css('a').map { |node| node.text.squish }
  end

  context 'when the order is held' do
    let(:status) { Order::HOLD }

    %i[box_office administrator].each do |persona|
      it "has Cancel Order and no Fulfill Order for #{persona}" do
        links = links_for(persona)

        expect(links).to include('Cancel Order')
        expect(links).not_to include('Fulfill Order')
      end
    end

    it 'has no Cancel Order for a theater user of its theater' do
      expect(links_for(:theater_user)).not_to include('Cancel Order', 'Fulfill Order', 'Refund Donation')
    end
  end

  context 'when the order is processed' do
    let(:status) { Order::PROCESSED }

    it 'has Fulfill Order and no Cancel Order for box office staff, who do not refund donations' do
      links = links_for(:box_office)

      expect(links).to include('Fulfill Order')
      expect(links).not_to include('Cancel Order', 'Refund Donation')
    end

    it 'has Fulfill Order and Refund Donation for an administrator' do
      links = links_for(:administrator)

      expect(links).to include('Fulfill Order', 'Refund Donation')
      expect(links).not_to include('Cancel Order')
    end

    it 'has none of the links for a theater user of its theater' do
      expect(links_for(:theater_user)).not_to include('Cancel Order', 'Fulfill Order', 'Refund Donation')
    end
  end
end
