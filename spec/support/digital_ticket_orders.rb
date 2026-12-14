# Processed digital orders at a venue whose location offers digital tickets
# (a :digital_ticket visit block), for the scanner specs. The clock is pinned
# to mid-day on the performance date, so "today" cannot drift at midnight.
#
#   require Rails.root.join('spec/support/digital_ticket_orders')
#   include_context 'digital ticket orders'
RSpec.shared_context 'digital ticket orders' do
  let(:door_date) { Date.current + 7.days }
  let(:door_noon) { Time.zone.local(door_date.year, door_date.month, door_date.day, 12) }

  let!(:door_location) { FactoryBot.create(:location, home: true, name: 'Main Building') }
  let(:door_venue) { FactoryBot.create(:venue, location: door_location) }
  let!(:door_digital_block) do
    FactoryBot.create(:visit_block, :digital_ticket, location: door_location, venues: [door_venue],
                                                     title: 'Your Ticket at the Door', body: 'Show this code.')
  end
  let(:door_theater) { FactoryBot.create(:theater) }
  let(:door_address) { FactoryBot.create(:address, email: 'customer@example.com') }

  # A performing class, so a fulfilled order earns the post-show follow-up.
  let(:regular_production) do
    FactoryBot.create(:production, theater: door_theater, venue: door_venue, name: 'Regular Play',
                                   production_class: Production::PRIMETIME)
  end
  let(:reserved_production) do
    FactoryBot.create(:production_with_reserved_seating, theater: door_theater, venue: door_venue,
                                                         name: 'Reserved Play')
  end

  def door_performance(production, date: door_date)
    FactoryBot.create(:performance, production: production, performance_date: date)
  end

  # A Processed order for a pair of tickets, digital unless told otherwise.
  def door_order(production = regular_production, digital: true, date: door_date,
                 performance: door_performance(production, date: date),
                 traits: %i[for_a_pair_of_tickets paid_with_cash])
    order = FactoryBot.create(:ticket_order, *traits, performance: performance, address: door_address)
    order.hold_under = 'Test Customer'
    order.status = Order::PROCESSED
    order.digital_ticket = digital
    order.save!
    expect(order.reload.digital_ticket).to be(digital)
    order
  end

  def reserved_door_order(**opts)
    door_order(reserved_production, traits: %i[reserved_seating for_a_pair_of_tickets paid_with_cash], **opts)
  end
end
