require 'rails_helper'

# Characterization spec for TicketOrder#wheelchair_requested?. A rubocop autocorrect
# rewrote `!seats.select { |sa| !sa.accessibility.blank? }.empty?` into
# `!seats.reject { |sa| sa.accessibility.blank? }.empty?` (Style/InverseMethods).
# These are equivalent; this pins that behavior across both branches of the method.
# The seat branch now asks SeatAssignment#wheelchair?.
RSpec.describe TicketOrder, '#wheelchair_requested?' do
  subject(:order) { described_class.new }

  # A real unsaved assignment, so wheelchair? answers from accessibility.
  def seat(accessibility)
    SeatAssignment.new(accessibility: accessibility)
  end

  def stub_seating(reserved:, seats: [])
    production = instance_double(Production, has_reserved_seating?: reserved)
    performance = instance_double(Performance, production: production)
    allow(order).to receive(:performance).and_return(performance)
    allow(order).to receive(:seats).and_return(seats)
  end

  context 'via the special_request field' do
    it 'is true for a no-transfer wheelchair request' do
      order.special_request = TicketOrder::WHEELCHAIR
      expect(order.wheelchair_requested?).to be true
    end

    it 'is true for a can-transfer wheelchair request' do
      order.special_request = TicketOrder::WHEELCHAIR_TRANSFER
      expect(order.wheelchair_requested?).to be true
    end

    it 'is false for an unrelated request when not reserved seating' do
      order.special_request = TicketOrder::STAIRS
      stub_seating(reserved: false)
      expect(order.wheelchair_requested?).to be false
    end
  end

  context 'via a reserved-seating accessibility seat' do
    before { order.special_request = nil }

    it 'is true when at least one assigned seat has an accessibility value' do
      stub_seating(reserved: true, seats: [seat(nil), seat('wheelchair')])
      expect(order.wheelchair_requested?).to be true
    end

    it 'is true when a seat is booked for a patron who transfers from a wheelchair' do
      stub_seating(reserved: true, seats: [seat(nil), seat('transfer')])
      expect(order.wheelchair_requested?).to be true
    end

    it 'is false when no assigned seat has an accessibility value' do
      stub_seating(reserved: true, seats: [seat(nil), seat('')])
      expect(order.wheelchair_requested?).to be false
    end

    it 'is false for an unknown accessibility value' do
      stub_seating(reserved: true, seats: [seat('yes')])
      expect(order.wheelchair_requested?).to be false
    end

    it 'is false for general admission even with an accessibility seat' do
      stub_seating(reserved: false, seats: [seat('wheelchair')])
      expect(order.wheelchair_requested?).to be false
    end
  end
end

# Per-seat wheelchair choices worded like the general admission requests,
# for the house management report.
RSpec.describe TicketOrder, '#seat_wheelchair_requests' do
  subject(:order) { described_class.new }

  def seat(location, accessibility = nil)
    SeatAssignment.new(seat: Seat.new(location: location), accessibility: accessibility)
  end

  def stub_seating(seats, reserved: true)
    production = instance_double(Production, has_reserved_seating?: reserved)
    performance = instance_double(Performance, production: production)
    allow(order).to receive(:performance).and_return(performance)
    allow(order).to receive(:seats).and_return(seats)
  end

  it 'names the seats of a patron who remains in the wheelchair' do
    stub_seating([seat('A-05'), seat('A-06', 'wheelchair')])

    expect(order.seat_wheelchair_requests).to eq(["#{TicketOrder::WHEELCHAIR}: A-06"])
    expect(order.seat_wheelchair_requests).to eq(['Wheelchair (no transfer): A-06'])
  end

  it 'names transfer seats sorted by location' do
    stub_seating([seat('A-08', 'transfer'), seat('A-05'), seat('A-07', 'transfer')])

    expect(order.seat_wheelchair_requests).to eq(['Wheelchair (can transfer): A-07, A-08'])
  end

  it 'gives remain first, then transfer, when the order has both' do
    stub_seating([seat('A-08', 'transfer'), seat('A-06', 'wheelchair'), seat('A-07', 'transfer')])

    expect(order.seat_wheelchair_requests)
      .to eq(['Wheelchair (no transfer): A-06', 'Wheelchair (can transfer): A-07, A-08'])
  end

  it 'is empty when no seat carries a choice' do
    stub_seating([seat('A-05'), seat('A-06', ''), seat('A-07', 'yes')])

    expect(order.seat_wheelchair_requests).to eq([])
  end

  it 'is empty for a general admission production' do
    stub_seating([seat('A-06', 'wheelchair')], reserved: false)

    expect(order.seat_wheelchair_requests).to eq([])
  end

  it 'is empty for an order with no performance' do
    allow(order).to receive(:performance).and_return(nil)

    expect(order.seat_wheelchair_requests).to eq([])
  end
end
