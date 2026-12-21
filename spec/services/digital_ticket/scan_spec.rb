require 'rails_helper'
require Rails.root.join('spec/support/digital_ticket_orders')

# One scan of a digital ticket by an usher's phone: decides the outcome under
# a lock on the order, admits a Processed digital order for today (Fulfilled,
# stamped digital, never printed) and logs every attempt as a TicketScan.
RSpec.describe DigitalTicket::Scan do
  include_context 'digital ticket orders'

  around { |example| travel_to(door_noon) { example.run } }

  let(:device) { FactoryBot.create(:scanner_device, name: 'North Door') }
  let(:other_device) { FactoryBot.create(:scanner_device, name: 'South Door') }

  def scan(code, with: device, **opts)
    described_class.call(device: with, code: code, **opts)
  end

  def followups_for(order)
    OutreachTask.where(order_id: order.id).select { |t| t.method_symbol&.include?('followup') }
  end

  context 'with a Processed digital order for today' do
    let(:order) { door_order }

    it 'admits it, fulfilling the order digitally at the scan time' do
      outcome = scan(order.ticket_token)

      expect(outcome.result).to eq(TicketScan::ADMITTED)
      order.reload
      expect(order.status).to eq(Order::FULFILLED)
      expect(order.fulfilled_via).to eq('digital')
      expect(order.fulfilled_at).to eq(door_noon)
    end

    it 'still admits it after the venue stops offering digital tickets' do
      order
      door_digital_block.destroy!

      outcome = scan(order.ticket_token)

      expect(outcome.result).to eq(TicketScan::ADMITTED)
      order.reload
      expect(order.status).to eq(Order::FULFILLED)
      expect(order.fulfilled_via).to eq('digital')
      expect(order.digital_ticket).to be(true)
    end

    it 'logs a TicketScan with the device, order and result' do
      outcome = scan(order.ticket_token)

      ticket_scan = TicketScan.find_by!(order_id: order.id)
      expect(outcome.ticket_scan).to eq(ticket_scan)
      expect(ticket_scan.scanner_device).to eq(device)
      expect(ticket_scan.result).to eq(TicketScan::ADMITTED)
      expect(ticket_scan.scanned_at).to eq(door_noon)
      expect(ticket_scan.offline).to be(false)
    end

    it 'sends nothing to the printer' do
      allow(Resque).to receive(:enqueue).and_call_original
      expect(PrintingService).not_to receive(:print_order)
      expect(PrintingService).not_to receive(:print_orders)

      scan(order.ticket_token)

      expect(Resque).not_to have_received(:enqueue).with(PrintTicketOrder, any_args)
    end

    it 'schedules the follow-up as for a printed order' do
      expect(followups_for(order)).to be_empty

      scan(order.ticket_token)

      expect(followups_for(order).map(&:method_symbol)).to eq(['first_time_followup'])
    end

    it 'marks the device as seen' do
      scan(order.ticket_token)

      expect(device.reload.last_seen_at).to eq(door_noon)
    end

    it 'accepts the full ticket URL' do
      expect(scan(DigitalTicket.url_for(order)).result).to eq(TicketScan::ADMITTED)
    end

    it 'answers a second scan as already admitted, naming the first device' do
      scan(order.ticket_token)
      before = order.reload.attributes

      outcome = scan(order.ticket_token, with: other_device)

      expect(outcome.result).to eq(TicketScan::ALREADY_ADMITTED)
      expect(order.reload.attributes).to eq(before)
      payload = outcome.to_h
      expect(payload).to include(first_admitted_via: 'digital', first_admitted_by: 'North Door')
      expect(Time.iso8601(payload[:first_admitted_at])).to eq(door_noon)
      expect(TicketScan.where(order_id: order.id).pluck(:result))
        .to contain_exactly(TicketScan::ADMITTED, TicketScan::ALREADY_ADMITTED)
    end
  end

  it 'answers an order fulfilled on paper as already admitted on paper' do
    order = door_order
    order.status = Order::FULFILLED
    order.stamp_fulfillment(DigitalTicketable::FULFILLED_VIA_PAPER, at: door_noon - 1.hour)
    order.save!

    outcome = scan(order.ticket_token)

    expect(outcome.result).to eq(TicketScan::ALREADY_ADMITTED)
    payload = outcome.to_h
    expect(payload).to include(first_admitted_via: 'paper', first_admitted_by: nil)
    expect(Time.iso8601(payload[:first_admitted_at])).to eq(door_noon - 1.hour)
  end

  it 'refuses an order for another date and leaves it Processed' do
    order = door_order(date: door_date + 1.day)

    outcome = scan(order.ticket_token)

    expect(outcome.result).to eq(TicketScan::WRONG_PERFORMANCE)
    expect(order.reload.status).to eq(Order::PROCESSED)
    expect(order.fulfilled_at).to be_nil
  end

  describe 'orders the door cannot admit' do
    let(:order) { door_order }

    it 'sends an order switched to pickup to the box office' do
      order.switch_to_pickup!

      expect(scan(order.ticket_token).result).to eq(TicketScan::SEE_BOX_OFFICE)
      expect(order.reload.status).to eq(Order::PROCESSED)
    end

    [Order::HOLD, Order::UNCLAIMED].each do |status|
      it "sends a #{status} order to the box office" do
        order.update_column(:status, status)

        expect(scan(order.ticket_token).result).to eq(TicketScan::SEE_BOX_OFFICE)
        expect(order.reload.status).to eq(status)
      end
    end

    [Order::REFUNDED, Order::CANCELED, Order::EXCHANGED].each do |status|
      it "refuses a #{status} order as not valid" do
        order.update_column(:status, status)

        outcome = scan(order.ticket_token)

        expect(outcome.result).to eq(TicketScan::NOT_VALID)
        expect(outcome.ticket_scan.order_id).to eq(order.id)
        expect(order.reload.status).to eq(status)
      end
    end
  end

  ['an unknown token', 'garbage', ''].each do |label|
    it "refuses #{label.presence || 'a blank code'} as not valid and logs a scan without an order" do
      code = { 'an unknown token' => SecureRandom.urlsafe_base64(24), 'garbage' => 'not a ticket %%%',
               '' => '' }.fetch(label)

      outcome = nil
      expect { outcome = scan(code) }.to change(TicketScan, :count).by(1)

      expect(outcome.result).to eq(TicketScan::NOT_VALID)
      expect(outcome.order).to be_nil
      expect(outcome.ticket_scan.order_id).to be_nil
      expect(outcome.to_h).to eq(result: 'not_valid', message: 'Not a valid ticket', order_id: nil)
    end
  end

  describe 'payload' do
    it 'describes a reserved order by its seats' do
      order = reserved_door_order
      seats = order.seats.map { |sa| sa.seat.location }.sort
      expect(seats.size).to eq(2)

      payload = scan(order.ticket_token).to_h

      expect(payload).to include(result: 'admitted', message: 'Admitted', order_id: order.id,
                                 seating: 'reserved', seats: seats, holder_name: 'Test Customer',
                                 production: 'Reserved Play',
                                 performance_at: order.performance.performance_at.iso8601)
      expect(payload).not_to have_key(:ticket_count)
    end

    it 'describes a general admission order by its ticket count' do
      order = door_order

      payload = scan(order.ticket_token).as_json

      expect(payload).to include('seating' => 'general', 'ticket_count' => 2, 'holder_name' => 'Test Customer',
                                 'production' => 'Regular Play', 'message' => 'Admitted',
                                 'performance_at' => order.performance.performance_at.iso8601)
      expect(payload).not_to have_key('seats')
    end
  end

  describe 'a retried upload (client_scan_id)' do
    let(:order) { door_order }

    it 'returns the first outcome without logging again or touching the order' do
      first = scan(order.ticket_token, client_scan_id: 'scan-1')
      before = order.reload.attributes

      again = nil
      expect { again = scan(order.ticket_token, client_scan_id: 'scan-1') }.not_to change(TicketScan, :count)

      expect(again.result).to eq(TicketScan::ADMITTED)
      expect(again.ticket_scan).to eq(first.ticket_scan)
      expect(order.reload.attributes).to eq(before)
    end

    it 'treats the same client_scan_id from another device as a separate scan' do
      scan(order.ticket_token, client_scan_id: 'scan-1')

      outcome = nil
      expect { outcome = scan(order.ticket_token, with: other_device, client_scan_id: 'scan-1') }
        .to change(TicketScan, :count).by(1)

      expect(outcome.result).to eq(TicketScan::ALREADY_ADMITTED)
    end
  end

  describe 'offline scans' do
    let(:order) { door_order }

    it 'admits at the phone time on the performance date' do
      earlier = door_noon - 1.hour

      outcome = scan(order.ticket_token, offline: true, scanned_at: earlier)

      expect(outcome.result).to eq(TicketScan::ADMITTED)
      expect(order.reload.fulfilled_at).to eq(earlier)
      expect(outcome.ticket_scan.offline).to be(true)
      expect(outcome.ticket_scan.scanned_at).to eq(earlier)
    end

    it 'clamps a phone time in the future to now' do
      outcome = scan(order.ticket_token, offline: true, scanned_at: door_noon + 3.hours)

      expect(outcome.ticket_scan.scanned_at).to eq(door_noon)
      expect(order.reload.fulfilled_at).to eq(door_noon)
    end

    it 'moves fulfilled_at back to an earlier offline scan' do
      scan(order.ticket_token)

      outcome = scan(order.ticket_token, with: other_device, offline: true, scanned_at: door_noon - 1.hour)

      expect(outcome.result).to eq(TicketScan::ALREADY_ADMITTED)
      expect(order.reload.fulfilled_at).to eq(door_noon - 1.hour)
    end

    it 'does not move fulfilled_at for a later offline scan' do
      scan(order.ticket_token)
      travel_to(door_noon + 1.hour)

      outcome = scan(order.ticket_token, with: other_device, offline: true, scanned_at: door_noon + 30.minutes)

      expect(outcome.result).to eq(TicketScan::ALREADY_ADMITTED)
      expect(order.reload.fulfilled_at).to eq(door_noon)
    end
  end

  describe 'the admission window around curtain' do
    let(:order) { door_order }
    let(:curtain) { order.performance.performance_at }

    def scan_at(offset)
      scan(order.ticket_token, scanned_at: curtain + offset)
    end

    it 'is 90 minutes' do
      expect(described_class::ADMISSION_WINDOW).to eq(90.minutes)
    end

    {
      'exactly 90 minutes before' => -90.minutes, '89 minutes before' => -89.minutes,
      '89 minutes after' => 89.minutes, 'exactly 90 minutes after' => 90.minutes
    }.each do |label, offset|
      it "admits a scan #{label} curtain" do
        curtain
        travel_to(curtain + offset)
        expect(scan_at(offset).result).to eq(TicketScan::ADMITTED)
        expect(order.reload.status).to eq(Order::FULFILLED)
        expect(order.fulfilled_at).to eq(curtain + offset)
      end
    end

    { '91 minutes before' => -91.minutes, '91 minutes after' => 91.minutes }.each do |label, offset|
      it "refuses a scan #{label} curtain and leaves the order Processed" do
        curtain
        travel_to(curtain + offset)
        expect(scan_at(offset).result).to eq(TicketScan::WRONG_PERFORMANCE)
        expect(order.reload.status).to eq(Order::PROCESSED)
        expect(order.fulfilled_at).to be_nil
      end
    end

    it 'refuses a matinee ticket scanned at the evening show the same date' do
      matinee = door_performance(regular_production, date: door_date)
      matinee.update_columns(performance_time: Time.zone.local(2000, 1, 1, 14, 0))
      order = door_order(performance: matinee.reload)
      evening = Time.zone.local(door_date.year, door_date.month, door_date.day, 19, 30)

      travel_to(evening)
      outcome = scan(order.ticket_token)

      expect(outcome.result).to eq(TicketScan::WRONG_PERFORMANCE)
      expect(order.reload.status).to eq(Order::PROCESSED)
      expect(order.fulfilled_at).to be_nil
    end

    it 'judges an offline scan by when it was scanned, not when it was uploaded' do
      scanned = curtain - 30.minutes
      curtain
      travel_to(curtain + 5.hours)
      outcome = scan(order.ticket_token, offline: true, scanned_at: scanned)

      expect(outcome.result).to eq(TicketScan::ADMITTED)
      expect(order.reload.fulfilled_at).to eq(scanned)
    end

    it 'names the ticket performance date and time in the wrong-performance message' do
      curtain
      travel_to(curtain + 3.hours)
      outcome = scan(order.ticket_token)

      expected = "#{curtain.to_date.to_formatted_s(:numeric_date)} at #{curtain.to_formatted_s(:hour_min).strip}"
      expect(outcome.message).to eq("#{DigitalTicket::ScanOutcome::MESSAGES.fetch(TicketScan::WRONG_PERFORMANCE)}: #{expected}")
      expect(outcome.message).to include('Ticket is for another performance')
    end
  end

  # A device assigned to a venue admits only tickets for productions there;
  # a ticket for another venue is wrong_performance before anything else.
  describe 'a device assigned to a venue' do
    let(:studio_two) do
      FactoryBot.create(:venue, location: door_location, name: 'Studio Two').tap do |venue|
        FactoryBot.create(:visit_block, :digital_ticket, location: door_location, venues: [venue])
      end
    end
    let(:studio_two_production) do
      FactoryBot.create(:production, theater: door_theater, venue: studio_two, name: 'Studio Two Play',
                                     production_class: Production::PRIMETIME)
    end
    let(:venue_device) { FactoryBot.create(:scanner_device, name: 'Studio One Door', venue: door_venue) }
    let(:elsewhere) { door_order(studio_two_production) }

    def another_venue_message(order)
      performance = order.performance
      "Ticket is for another venue: Studio Two, #{performance.performance_date.strftime('%m/%d/%Y')} " \
        "at #{performance.performance_at.strftime('%-l:%M%p')}"
    end

    it 'refuses a ticket for another venue inside the admission window' do
      expect((elsewhere.performance.performance_at - Time.current).abs).to be <= described_class::ADMISSION_WINDOW

      expect(scan(elsewhere.ticket_token, with: venue_device).result).to eq(TicketScan::WRONG_PERFORMANCE)
    end

    it 'refuses a ticket for another venue whose order is already Fulfilled, rather than already admitted' do
      elsewhere.update!(status: Order::FULFILLED, fulfilled_via: 'digital', fulfilled_at: door_noon - 1.hour)

      expect(scan(elsewhere.ticket_token, with: venue_device).result).to eq(TicketScan::WRONG_PERFORMANCE)
    end

    it 'refuses a ticket for another venue that would otherwise go to the box office' do
      elsewhere.switch_to_pickup!

      expect(scan(elsewhere.ticket_token, with: venue_device).result).to eq(TicketScan::WRONG_PERFORMANCE)
    end

    it 'leaves the order untouched and logs a wrong_performance scan for the device' do
      elsewhere
      before = elsewhere.reload.attributes.slice('status', 'fulfilled_at', 'fulfilled_via')

      outcome = nil
      expect { outcome = scan(elsewhere.ticket_token, with: venue_device) }.to change(TicketScan, :count).by(1)

      expect(elsewhere.reload.attributes.slice('status', 'fulfilled_at', 'fulfilled_via')).to eq(before)
      expect(elsewhere.status).to eq(Order::PROCESSED)
      expect(outcome.ticket_scan).to have_attributes(scanner_device_id: venue_device.id, order_id: elsewhere.id,
                                                     result: TicketScan::WRONG_PERFORMANCE)
    end

    it 'leaves an already Fulfilled order for another venue untouched' do
      elsewhere.update!(status: Order::FULFILLED, fulfilled_via: 'digital', fulfilled_at: door_noon - 1.hour)
      before = elsewhere.reload.attributes.slice('status', 'fulfilled_at', 'fulfilled_via')

      scan(elsewhere.ticket_token, with: venue_device, offline: true, scanned_at: door_noon - 2.hours)

      expect(elsewhere.reload.attributes.slice('status', 'fulfilled_at', 'fulfilled_via')).to eq(before)
    end

    it 'still refuses an unknown code as not valid' do
      outcome = scan(SecureRandom.urlsafe_base64(24), with: venue_device)

      expect(outcome.result).to eq(TicketScan::NOT_VALID)
      expect(outcome.message).to eq('Not a valid ticket')
    end

    it 'still refuses a refunded ticket for another venue as not valid' do
      elsewhere.update_column(:status, Order::REFUNDED)

      expect(scan(elsewhere.ticket_token, with: venue_device).result).to eq(TicketScan::NOT_VALID)
    end

    it 'admits a ticket for its own venue inside the admission window' do
      order = door_order

      expect(scan(order.ticket_token, with: venue_device).result).to eq(TicketScan::ADMITTED)
      expect(order.reload.status).to eq(Order::FULFILLED)
    end

    it 'leaves a device without a venue admitting a ticket at any venue' do
      expect(device.venue).to be_nil

      expect(scan(elsewhere.ticket_token).result).to eq(TicketScan::ADMITTED)
      expect(elsewhere.reload.status).to eq(Order::FULFILLED)
    end

    describe 'the message' do
      it 'names the other venue and the ticket date and time' do
        outcome = scan(elsewhere.ticket_token, with: venue_device)

        expect(outcome.message).to eq(another_venue_message(elsewhere))
        expect(outcome.message)
          .to match(%r{\ATicket is for another venue: Studio Two, \d{2}/\d{2}/\d{4} at \d{1,2}:\d{2}(AM|PM)\z})
        expect(outcome.to_h[:message]).to eq(outcome.message)
      end

      it 'is the plain another-performance message from a device without a venue' do
        curtain = elsewhere.performance.performance_at
        travel_to(curtain + 3.hours)

        outcome = scan(elsewhere.ticket_token)

        expect(outcome.result).to eq(TicketScan::WRONG_PERFORMANCE)
        expect(outcome.message).to start_with('Ticket is for another performance: ')
        expect(outcome.message).not_to include('venue')
      end

      it 'is the plain another-performance message for its own venue outside the window' do
        order = door_order
        curtain = order.performance.performance_at
        travel_to(curtain + 3.hours)

        outcome = scan(order.ticket_token, with: venue_device)

        expect(outcome.result).to eq(TicketScan::WRONG_PERFORMANCE)
        expect(outcome.message).to eq("Ticket is for another performance: #{curtain.strftime('%m/%d/%Y')} " \
                                      "at #{curtain.strftime('%-l:%M%p')}")
      end

      it 'is the same for a replayed scan with the same client_scan_id' do
        first = scan(elsewhere.ticket_token, with: venue_device, client_scan_id: 'venue-1')

        again = nil
        expect { again = scan(elsewhere.ticket_token, with: venue_device, client_scan_id: 'venue-1') }
          .not_to change(TicketScan, :count)

        expect(again.result).to eq(TicketScan::WRONG_PERFORMANCE)
        expect(again.message).to eq(first.message)
        expect(again.message).to eq(another_venue_message(elsewhere))
      end
    end
  end

  # A development setting: DigitalTicket.pretend_time stands in for the scan
  # time when judging the admission window, and nowhere else.
  describe 'with a pretend time set' do
    let(:pretend_date) { door_date + 90.days }
    let(:pretend_order) { door_order(date: pretend_date) }
    let(:pretend_curtain) { pretend_order.performance.performance_at }

    def pretend_it_is(time)
      allow(DigitalTicket).to receive(:pretend_time).and_return(time)
    end

    it 'admits an order months from the real clock but within 90 minutes of the pretend time' do
      pretend_it_is(pretend_curtain - 30.minutes)
      expect((pretend_curtain - Time.current).abs).to be > 60.days

      outcome = scan(pretend_order.ticket_token)

      expect(outcome.result).to eq(TicketScan::ADMITTED)
      pretend_order.reload
      expect(pretend_order.status).to eq(Order::FULFILLED)
      expect(pretend_order.fulfilled_via).to eq('digital')
      expect(pretend_order.fulfilled_at).to eq(door_noon)
      expect(outcome.ticket_scan.scanned_at).to eq(door_noon)
    end

    it 'admits a scan exactly 90 minutes from the pretend time' do
      pretend_it_is(pretend_curtain - 90.minutes)

      expect(scan(pretend_order.ticket_token).result).to eq(TicketScan::ADMITTED)
      expect(pretend_order.reload.status).to eq(Order::FULFILLED)
    end

    it 'refuses a scan 91 minutes from the pretend time and leaves the order Processed' do
      pretend_it_is(pretend_curtain + 91.minutes)

      expect(scan(pretend_order.ticket_token).result).to eq(TicketScan::WRONG_PERFORMANCE)
      expect(pretend_order.reload.status).to eq(Order::PROCESSED)
      expect(pretend_order.fulfilled_at).to be_nil
    end

    it 'refuses an order for the real current time while a far-away pretend time is set' do
      order = door_order
      expect((order.performance.performance_at - Time.current).abs).to be <= described_class::ADMISSION_WINDOW
      pretend_it_is(door_noon + 60.days)

      expect(scan(order.ticket_token).result).to eq(TicketScan::WRONG_PERFORMANCE)
      expect(order.reload.status).to eq(Order::PROCESSED)
    end

    it 'judges an offline scan by the pretend time too, keeping the phone time as fulfilled_at' do
      pretend_it_is(pretend_curtain)
      earlier = door_noon - 1.hour

      outcome = scan(pretend_order.ticket_token, offline: true, scanned_at: earlier)

      expect(outcome.result).to eq(TicketScan::ADMITTED)
      expect(pretend_order.reload.fulfilled_at).to eq(earlier)
      expect(outcome.ticket_scan.scanned_at).to eq(earlier)
    end

    it 'still answers an already admitted order as already admitted' do
      pretend_it_is(pretend_curtain)
      scan(pretend_order.ticket_token)

      outcome = scan(pretend_order.ticket_token, with: other_device)

      expect(outcome.result).to eq(TicketScan::ALREADY_ADMITTED)
      expect(outcome.to_h).to include(first_admitted_via: 'digital', first_admitted_by: 'North Door')
    end

    it 'still refuses a refunded order as not valid' do
      pretend_it_is(pretend_curtain)
      pretend_order.update_column(:status, Order::REFUNDED)

      expect(scan(pretend_order.ticket_token).result).to eq(TicketScan::NOT_VALID)
      expect(pretend_order.reload.status).to eq(Order::REFUNDED)
    end

    it 'still sends an order switched to pickup to the box office' do
      pretend_it_is(pretend_curtain)
      pretend_order.switch_to_pickup!

      expect(scan(pretend_order.ticket_token).result).to eq(TicketScan::SEE_BOX_OFFICE)
      expect(pretend_order.reload.status).to eq(Order::PROCESSED)
    end
  end
end
