require 'rails_helper'

# GET /t/:token is the public page a digital ticket's QR code opens. Until the
# order is Fulfilled it shows only the production's name and a line to show the
# code to the usher; once Fulfilled it shows the performance and the seats. It
# is never indexed or cached and changes nothing: only the usher app's scan
# admits anyone.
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

  describe 'whatever the status of an order not yet admitted' do
    let(:order) { order_for(regular_production) }

    def page_for(status)
      order.update_columns(status: status)
      visit_ticket(order)
      expect(response).to have_http_status(:ok)
      response.body
    end

    it 'is the same page for Processed, Canceled and Refunded orders' do
      bodies = [Order::PROCESSED, Order::CANCELED, Order::REFUNDED].map { |s| page_for(s) }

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

  describe 'once the order is Fulfilled' do
    let(:usher_line) { 'Show the QR code in your email to the usher at the door.' }

    def fulfill(order, via: DigitalTicketable::FULFILLED_VIA_DIGITAL)
      order.update_columns(status: Order::FULFILLED, fulfilled_via: via, fulfilled_at: Time.current)
      order
    end

    def performance_line_for(order)
      performance = order.performance
      "#{performance.performance_date.to_formatted_s(:long_with_day_of_week)} " \
        "#{performance.performance_at.to_formatted_s(:hour_min).strip}"
    end

    def ticket_section
      Nokogiri::HTML(response.body).at_css('.digital-ticket')
    end

    def seat_labels_for(order)
      order.seats.map { |sa| sa.seat.location }.sort
    end

    def reserved_order(traits)
      order_for(reserved_production, traits: [:reserved_seating, *traits, :paid_with_cash])
    end

    context 'with reserved seating for two' do
      let(:order) { fulfill(reserved_order([:for_a_pair_of_tickets])) }

      before { visit_ticket(order) }

      it 'shows the performance, the checked-in line and both seats in order' do
        labels = seat_labels_for(order)
        expect(labels.size).to eq(2)

        expect(response).to have_http_status(:ok)
        expect(ticket_section.at_css('.digital-ticket__performance').text.squish).to eq(performance_line_for(order))
        expect(ticket_section.at_css('.digital-ticket__checked-in').text.squish).to eq("You're checked in.")
        expect(ticket_section.at_css('.digital-ticket__seating-label').text.squish).to eq('Your seats')
        expect(ticket_section.css('li.digital-ticket__seat').map { |li| li.text.squish }).to eq(labels)
      end

      it 'drops the usher instruction' do
        expect(text).not_to include(usher_line)
        expect(ticket_section.at_css('.digital-ticket__instruction')).to be_nil
      end

      it 'shows the performance line in the house date and time format' do
        performance = order.performance
        expect(performance_line_for(order)).to match(/\A[A-Z][a-z]+day, [A-Z][a-z]+ \d{2} \d{4} \d{1,2}:\d{2}[AP]M\z/)
        expect(text).to include(performance.performance_date.to_formatted_s(:long_with_day_of_week))
      end

      it 'shows nothing private about the order' do
        section = ticket_section
        expect(text).not_to include('Test Customer')
        expect(text).not_to include(address.full_name) if address.full_name.present?
        expect(response.body).not_to include('customer@example.com')
        expect(text).not_to include("Order ##{order.id}")
        expect(response.body).not_to include('<img')
        expect(section.css('a[href]')).to be_empty
      end

      it 'is still never indexed or cached' do
        expect(response.headers['X-Robots-Tag']).to eq('noindex')
        expect(response.headers['Cache-Control']).to include('no-store')
      end
    end

    context 'with reserved seating for one' do
      it 'says "Your seat" and lists the one seat' do
        order = fulfill(reserved_order([:for_a_single_ticket]))
        labels = seat_labels_for(order)
        expect(labels.size).to eq(1)

        visit_ticket(order)

        expect(ticket_section.at_css('.digital-ticket__seating-label').text.squish).to eq('Your seat')
        expect(ticket_section.css('li.digital-ticket__seat').map { |li| li.text.squish }).to eq(labels)
      end
    end

    context 'with general admission' do
      it 'shows "General admission · 2 tickets" and no seat list' do
        visit_ticket(fulfill(order_for(regular_production)))

        expect(ticket_section.at_css('.digital-ticket__seating-label').text.squish)
          .to eq('General admission · 2 tickets')
        expect(ticket_section.at_css('.digital-ticket__seats')).to be_nil
        expect(ticket_section.css('li.digital-ticket__seat')).to be_empty
        expect(text).to include("You're checked in.")
        expect(text).not_to include(usher_line)
      end

      it 'shows "General admission · 1 ticket" for a single ticket' do
        order = fulfill(order_for(regular_production, traits: %i[for_a_single_ticket paid_with_cash]))

        visit_ticket(order)

        expect(ticket_section.at_css('.digital-ticket__seating-label').text.squish)
          .to eq('General admission · 1 ticket')
        expect(ticket_section.at_css('.digital-ticket__seats')).to be_nil
      end

      it 'shows nothing private about the order' do
        order = fulfill(order_for(regular_production))

        visit_ticket(order)

        expect(text).not_to include('Test Customer')
        expect(response.body).not_to include('customer@example.com')
        expect(text).not_to include("Order ##{order.id}")
        expect(response.body).not_to include('<img')
        expect(ticket_section.css('a[href]')).to be_empty
        expect(response.headers['X-Robots-Tag']).to eq('noindex')
        expect(response.headers['Cache-Control']).to include('no-store')
      end
    end

    describe 'fulfilled by printing rather than by scan' do
      it 'shows the same page for a reserved order' do
        scanned = fulfill(reserved_order([:for_a_pair_of_tickets]))
        visit_ticket(scanned)
        scanned_section = ticket_section.text.squish

        scanned.update_columns(fulfilled_via: DigitalTicketable::FULFILLED_VIA_PAPER)
        visit_ticket(scanned)

        expect(ticket_section.text.squish).to eq(scanned_section)
        expect(text).to include("You're checked in.")
        expect(ticket_section.css('li.digital-ticket__seat').size).to eq(2)
      end

      it 'shows the checked-in page for a general admission order' do
        order = fulfill(order_for(regular_production), via: DigitalTicketable::FULFILLED_VIA_PAPER)

        visit_ticket(order)

        expect(text).to include("You're checked in.")
        expect(text).to include('General admission · 2 tickets')
        expect(text).to include(performance_line_for(order))
        expect(text).not_to include(usher_line)
      end
    end

    context 'with reserved seating but no seat labels' do
      it 'shows only the checked-in line and the performance, with no empty seats heading' do
        order = fulfill(reserved_order([:for_a_pair_of_tickets]))
        SeatAssignment.where(order_uuid: order.uuid).delete_all
        expect(order.reload.door_seating).to eq(seating: 'reserved', seats: [])

        visit_ticket(order)

        expect(response).to have_http_status(:ok)
        expect(ticket_section.at_css('.digital-ticket__performance').text.squish).to eq(performance_line_for(order))
        expect(text).to include("You're checked in.")
        expect(ticket_section.at_css('.digital-ticket__seating-label')).to be_nil
        expect(ticket_section.at_css('.digital-ticket__seats')).to be_nil
        expect(text).not_to include('Your seat')
      end
    end
  end

  describe 'minimal page for every status but Fulfilled' do
    def expect_minimal_page(order)
      visit_ticket(order)
      doc = Nokogiri::HTML(response.body)

      expect(response).to have_http_status(:ok)
      expect(text).to include('Show the QR code in your email to the usher at the door.')
      expect(text).not_to include("You're checked in.")
      expect(doc.at_css('.digital-ticket__performance')).to be_nil
      expect(doc.at_css('.digital-ticket__checked-in')).to be_nil
      expect(doc.at_css('.digital-ticket__seating-label')).to be_nil
      expect(doc.css('li.digital-ticket__seat')).to be_empty
      expect(text).not_to include(order.performance.performance_date.to_formatted_s(:long_with_day_of_week))
    end

    let(:order) { order_for(reserved_production, traits: %i[reserved_seating for_a_pair_of_tickets paid_with_cash]) }

    [Order::PROCESSED, Order::UNCLAIMED, Order::HOLD, Order::REFUNDED, Order::CANCELED, Order::EXCHANGED]
      .each do |status|
      it "renders it for a #{status} order" do
        order.update_columns(status: status)
        order.update_columns(fulfilled_via: DigitalTicketable::FULFILLED_VIA_DIGITAL) if status == Order::UNCLAIMED

        expect_minimal_page(order)
      end
    end

    it 'renders it for an order switched to pickup' do
      order.update!(digital_ticket: false)
      expect(order.reload.digital_ticket).to be(false)

      expect_minimal_page(order)
    end
  end

  describe 'not found' do
    it 'returns 404 for an unknown token' do
      get digital_ticket_path(token: 'no-such-token-anywhere')

      expect(response).to have_http_status(:not_found)
      expect(text).to include('You have been directed to a page that is not active.')
      expect(response.body).not_to include('digital-ticket')
      expect(text).not_to include("You're checked in.")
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
