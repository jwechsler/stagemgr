require 'rails_helper'

RSpec.describe OrderDecorator do
  describe '#description_with_placed_date' do
    it 'appends a ", placed MM/DD" suffix to the description' do
      order = FactoryBot.create(:ticket_order, created_at: Time.current)

      text = order.decorate.description_with_placed_date

      expect(text).to eq("#{order.decorate.description}, placed #{order.created_at.strftime('%m/%d')}")
    end
  end

  describe 'digital ticket icon' do
    def icon(order)
      Nokogiri::HTML.fragment(order.decorate.id).at_css('svg.digital-order-icon')
    end

    def queries_during(&block)
      queries = []
      callback = lambda do |_name, _start, _finish, _id, payload|
        queries << payload[:sql] unless payload[:name] == 'SCHEMA' || payload[:cached]
      end
      ActiveSupport::Notifications.subscribed(callback, 'sql.active_record', &block)
      queries
    end

    def digital_order
      order = FactoryBot.create(:ticket_order, :for_a_pair_of_tickets, :paid_with_cash)
      venue = order.performance.production.venue
      FactoryBot.create(:visit_block, :digital_ticket, location: venue.location, venues: [venue])
      order.update!(digital_ticket: true)
      order
    end

    it 'follows the order number link with an icon for a digital ticket order, with no extra query' do
      loaded = TicketOrder.find(digital_order.id)

      html = nil
      queries = queries_during { html = loaded.decorate.id }
      svg = Nokogiri::HTML.fragment(html).at_css('svg.digital-order-icon')

      expect(svg['role']).to eq('img')
      expect(svg['aria-label']).to eq('Digital ticket')
      expect(svg.at_css('title').text).to eq('Digital ticket')
      expect(Nokogiri::HTML.fragment(html).at_css('a').text).to eq(loaded.id.to_s)
      expect(queries).to be_empty
    end

    it 'has no icon for a pickup ticket order' do
      order = FactoryBot.create(:ticket_order, :for_a_pair_of_tickets, :paid_with_cash)

      expect(order).not_to be_digital_ticket
      expect(order.decorate.digital_icon).to be_nil
      expect(icon(order)).to be_nil
    end

    it 'has no icon for a non-ticket order' do
      order = FactoryBot.create(:donation_order)

      expect(order.decorate.digital_icon).to be_nil
      expect(icon(order)).to be_nil
    end
  end

  describe '#status' do
    it 'carries no Digital text for a digital ticket order' do
      expect(Nokogiri::HTML.fragment(digital_status_order.decorate.status).text).not_to include('Digital')
    end

    def digital_status_order
      order = FactoryBot.create(:ticket_order, :for_a_pair_of_tickets, :paid_with_cash)
      venue = order.performance.production.venue
      FactoryBot.create(:visit_block, :digital_ticket, location: venue.location, venues: [venue])
      order.update!(digital_ticket: true)
      order
    end
  end
end
