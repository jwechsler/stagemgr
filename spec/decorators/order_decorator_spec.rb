require 'rails_helper'

RSpec.describe OrderDecorator do
  describe '#description_with_placed_date' do
    it 'appends a ", placed MM/DD" suffix to the description' do
      order = FactoryBot.create(:ticket_order, created_at: Time.current)

      text = order.decorate.description_with_placed_date

      expect(text).to eq("#{order.decorate.description}, placed #{order.created_at.strftime('%m/%d')}")
    end
  end

  describe '#status' do
    def digital_flag(order)
      Nokogiri::HTML.fragment(order.decorate.status).at_css('span.digital-flag')
    end

    def queries_during(&block)
      queries = []
      callback = lambda do |_name, _start, _finish, _id, payload|
        queries << payload[:sql] unless payload[:name] == 'SCHEMA' || payload[:cached]
      end
      ActiveSupport::Notifications.subscribed(callback, 'sql.active_record', &block)
      queries
    end

    it 'labels a digital ticket order Digital without a query beyond the loaded order' do
      order = FactoryBot.create(:ticket_order, :for_a_pair_of_tickets, :paid_with_cash)
      venue = order.performance.production.venue
      FactoryBot.create(:visit_block, :digital_ticket, location: venue.location, venues: [venue])
      order.update!(digital_ticket: true)
      loaded = TicketOrder.find(order.id)

      flag = nil
      queries = queries_during { flag = digital_flag(loaded) }

      expect(flag.text).to eq('Digital')
      expect(queries).to be_empty
    end

    it 'does not label a pickup ticket order' do
      order = FactoryBot.create(:ticket_order, :for_a_pair_of_tickets, :paid_with_cash)

      expect(order).not_to be_digital_ticket
      expect(digital_flag(order)).to be_nil
    end

    it 'does not label a non-ticket order' do
      expect(digital_flag(FactoryBot.create(:donation_order))).to be_nil
    end
  end
end
