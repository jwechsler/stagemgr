require 'rails_helper'

# GET /t/:token is the public page a digital ticket's QR code opens. It shows
# only the production's name and a line to show the code to the usher, for any
# order status. It is never indexed or cached and changes nothing: only the
# usher app's scan admits anyone.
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

    it 'shows the production heading and the usher line' do
      doc = Nokogiri::HTML(response.body)

      expect(response).to have_http_status(:ok)
      expect(doc.at_css('h3.digital-ticket__title').text.squish).to eq('Regular Play Digital Ticket')
      expect(text).to include('Show the QR code in your email to the usher at the door.')
    end

    it 'shows nothing else about the order' do
      expect(text).not_to include('Test Customer')
      expect(text).not_to include("Order ##{order.id}")
      expect(text).not_to include('2 tickets')
      expect(text).not_to include('Ready to scan')
      expect(response.body).not_to include('<img')
    end

    it 'is never indexed or cached' do
      expect(response.headers['X-Robots-Tag']).to eq('noindex')
      expect(response.headers['Cache-Control']).to include('no-store')
    end
  end

  context 'with a Processed digital reserved-seating order' do
    let(:order) { order_for(reserved_production, traits: %i[reserved_seating for_a_pair_of_tickets paid_with_cash]) }

    it 'does not show the seat labels' do
      labels = order.seats.map { |sa| sa.seat.location }.sort
      expect(labels.size).to eq(2)

      visit_ticket(order)

      expect(response).to have_http_status(:ok)
      expect(text).to include('Reserved Play Digital Ticket')
      labels.each { |label| expect(text).not_to include(label) }
      expect(response.body).not_to include('<img')
    end
  end

  context 'with a production image' do
    # 1x1 transparent PNG, enough for the medium variant to be generated.
    let(:tiny_png) do
      Base64.decode64(
        'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg=='
      )
    end

    it 'shows the promo image between the heading and the usher line' do
      regular_production.promo.attach(io: StringIO.new(tiny_png), filename: 'promo.png', content_type: 'image/png')

      visit_ticket(order_for(regular_production))

      doc = Nokogiri::HTML(response.body)
      image = doc.at_css('img.digital-ticket__image')
      expect(response).to have_http_status(:ok)
      expect(image).not_to be_nil
      expect(image['alt']).to eq('Regular Play')
      expect(doc.css('img').size).to eq(1)
      expect(doc.at_css('.digital-ticket').text.squish)
        .to eq('Regular Play Digital Ticket Show the QR code in your email to the usher at the door.')
      expect(doc.at_css('h3.digital-ticket__title').next_element).to eq(image)
    end

    it 'shows no image when the production has none' do
      visit_ticket(order_for(regular_production))

      expect(response.body).not_to include('digital-ticket__image')
      expect(response.body).not_to include('<img')
    end
  end

  describe 'whatever the order status' do
    let(:order) { order_for(regular_production) }

    def page_for(status)
      order.update_columns(status: status)
      visit_ticket(order)
      expect(response).to have_http_status(:ok)
      response.body
    end

    it 'is the same page for Processed, Fulfilled, Canceled and Refunded orders' do
      bodies = [Order::PROCESSED, Order::FULFILLED, Order::CANCELED, Order::REFUNDED].map { |s| page_for(s) }

      expect(bodies.map { |b| Nokogiri::HTML(b).css('.digital-ticket').text.squish }.uniq)
        .to eq(['Regular Play Digital Ticket Show the QR code in your email to the usher at the door.'])
    end

    it 'shows the same page for an order switched to pickup, keeping its token' do
      token = order.ticket_token
      order.update!(digital_ticket: false)
      expect(order.reload.ticket_token).to eq(token)

      visit_ticket(order)

      expect(response).to have_http_status(:ok)
      expect(text).to include('Regular Play Digital Ticket')
      expect(text).not_to include('see the box office')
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
