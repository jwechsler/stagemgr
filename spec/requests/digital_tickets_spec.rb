require 'rails_helper'

# GET /t/:token is the public page a digital ticket's QR code opens. It shows
# the order and where the ticket stands at the door, is never indexed or
# cached, and changes nothing: only the usher app's scan admits anyone.
RSpec.describe 'Digital ticket page', type: :request do
  let!(:home_location) { FactoryBot.create(:location, home: true, name: 'Main Building') }
  let(:venue) { FactoryBot.create(:venue, location: home_location) }
  let!(:digital_block) do
    FactoryBot.create(:visit_block, :digital_ticket, location: home_location, venues: [venue],
                                                     title: 'Your Ticket at the Door', body: 'Show this code.')
  end
  let(:theater) { FactoryBot.create(:theater) }
  let(:address) { FactoryBot.create(:address, email: 'customer@example.com') }

  let(:regular_production) do
    FactoryBot.create(:production, theater: theater, venue: venue, name: 'Regular Play')
  end
  let(:reserved_production) do
    FactoryBot.create(:production_with_reserved_seating, theater: theater, venue: venue, name: 'Reserved Play')
  end

  def order_for(production, digital: true, traits: %i[for_a_pair_of_tickets paid_with_cash])
    performance = FactoryBot.create(:performance, production: production, performance_date: Date.current + 7.days)
    order = FactoryBot.create(:ticket_order, *traits, performance: performance, address: address)
    order.hold_under = 'Test Customer'
    order.status = Order::PROCESSED
    order.digital_ticket = digital
    order.save!
    expect(order.reload.digital_ticket).to be(digital)
    order
  end

  def text
    Nokogiri::HTML(response.body).text.squish
  end

  def visit_ticket(order)
    get digital_ticket_path(token: order.ticket_token)
  end

  def ticket_scan_count
    ActiveRecord::Base.connection.select_value('SELECT COUNT(*) FROM ticket_scans').to_i
  end

  context 'with a Processed digital general admission order' do
    let(:order) { order_for(regular_production) }

    before { visit_ticket(order) }

    it 'shows the production, performance, order, holder and ticket count' do
      performance = order.performance

      expect(response).to have_http_status(:ok)
      expect(text).to include('Regular Play')
      expect(text).to include(
        "#{performance.performance_date.to_formatted_s(:long_ordinal)} at " \
        "#{performance.performance_time.to_formatted_s(:hour_min)}".squish
      )
      expect(text).to include("Order ##{order.id} under Test Customer")
      expect(text).to include('2 tickets')
      expect(text).not_to match(/2 tickets · Seats?/)
    end

    it 'shows the QR code as an inline JPEG data URI' do
      img = Nokogiri::HTML(response.body).at_css('img.digital-ticket__code')

      expect(response.body).to include('<img')
      expect(img['src']).to start_with('data:image/jpeg;base64,')
    end

    it 'says the ticket is ready to scan' do
      expect(text).to include('Ready to scan')
    end

    it 'is never indexed or cached' do
      expect(response.headers['X-Robots-Tag']).to eq('noindex')
      expect(response.headers['Cache-Control']).to include('no-store')
    end
  end

  context 'with a Processed digital reserved-seating order' do
    let(:order) { order_for(reserved_production, traits: %i[reserved_seating for_a_pair_of_tickets paid_with_cash]) }

    it 'lists the seat labels' do
      labels = order.seats.map { |sa| sa.seat.location }.sort
      expect(labels.size).to eq(2)

      visit_ticket(order)

      expect(response).to have_http_status(:ok)
      expect(text).to include("2 tickets · Seats #{labels.join(', ')}")
    end
  end

  it 'names the patron when the order has no hold_under name' do
    order = order_for(regular_production)
    order.update_columns(hold_under: nil)

    visit_ticket(order)

    expect(order.address.full_name).to be_present
    expect(text).to include("Order ##{order.id} under #{order.address.full_name}")
  end

  describe 'door status' do
    let(:order) { order_for(regular_production) }

    it 'says a Fulfilled ticket has already been used' do
      order.update_columns(status: Order::FULFILLED)
      visit_ticket(order)

      expect(text).to include('already been used')
      expect(text).not_to include('Ready to scan')
    end

    it 'sends an order switched to pickup to the box office, keeping its token' do
      token = order.ticket_token
      order.update!(digital_ticket: false)
      expect(order.reload.ticket_token).to eq(token)

      visit_ticket(order)

      expect(response).to have_http_status(:ok)
      expect(text).to include('see the box office')
      expect(text).not_to include('Ready to scan')
    end

    it 'sends an Unclaimed order to the box office' do
      order.update_columns(status: Order::UNCLAIMED)
      visit_ticket(order)

      expect(text).to include('see the box office')
    end

    [Order::REFUNDED, Order::CANCELED].each do |status|
      it "says a #{status} ticket is no longer valid" do
        order.update_columns(status: status)
        visit_ticket(order)

        expect(text).to include('no longer valid')
        expect(text).not_to include('Ready to scan')
      end
    end
  end

  describe 'not found' do
    it 'returns 404 for an unknown token' do
      get digital_ticket_path(token: 'no-such-token-anywhere')

      expect(response).to have_http_status(:not_found)
    end

    it 'never matches the token of an order that is not a ticket order' do
      donation = FactoryBot.create(:donation_order)
      donation.update_columns(ticket_token: 'donation-order-token-123')

      get digital_ticket_path(token: 'donation-order-token-123')

      expect(response).to have_http_status(:not_found)
    end
  end

  it 'changes nothing on the order and records no scan' do
    order = order_for(regular_production)
    before = order.reload.attributes.slice('updated_at', 'status', 'fulfilled_via', 'fulfilled_at')
    scans = ticket_scan_count

    travel 1.minute do
      visit_ticket(order)
    end

    expect(response).to have_http_status(:ok)
    expect(order.reload.attributes.slice('updated_at', 'status', 'fulfilled_via', 'fulfilled_at')).to eq(before)
    expect(ticket_scan_count).to eq(scans)
  end
end
