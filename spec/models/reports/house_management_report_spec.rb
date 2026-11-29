# frozen_string_literal: true

require 'rails_helper'
require Rails.root.join('spec/support/overflow_hold_fixtures')

RSpec.describe HouseManagementReport, type: :model do
  let!(:house) { Theater.default_theater || FactoryBot.create(:theater, theater_class: Theater::DEFAULT) }
  let(:report_date) { Date.current }
  let(:production) { FactoryBot.create(:production) }
  # Created before the performance, which snapshots the production's ticket
  # classes (the factory find_or_creates by class_code, so the code is unique).
  let!(:ticket_class) do
    FactoryBot.create(:ticket_class, class_code: 'HMRREG', complimentary: false, production: production)
  end
  let(:performance) { FactoryBot.create(:performance, production: production, performance_date: report_date) }

  def attending_order_for(address)
    order = FactoryBot.create(:ticket_order, address: address, performance: performance)
    order.ticket_line_items << FactoryBot.build(:ticket_line_item, order: order,
                                                                   ticket_class: ticket_class, ticket_count: 1)
    order.update!(status: Order::FULFILLED)
    order
  end

  def report_rows
    report = described_class.new(report_date)
    allow(report).to receive(:save_report_to_filestore)
    _headers, rows = report.create
    rows
  end

  def row_for(address)
    report_rows.find { |row| row[:patron_name] == address.full_name }
  end

  it 'leaves off a patron whose only tags are LGL ID and LGL Review' do
    address = FactoryBot.create(:address)
    address.set_lgl_id!(4242)
    address.lgl_review!('Also LGL constituent 99')
    attending_order_for(address)

    expect(row_for(address)).to be_nil
  end

  it 'leaves off a patron whose only tag is LGL Lapsed' do
    address = FactoryBot.create(:address)
    address.set_lgl_lapsed!('LYBUNT')
    attending_order_for(address)

    expect(row_for(address)).to be_nil
  end

  it 'lists a patron with a house tag and prints it' do
    address = FactoryBot.create(:address)
    address.address_tags.create!(tag_label: 'Wheelchair', tag_value: 'aisle', theater: house)
    attending_order_for(address)

    expect(row_for(address)[:notes]).to include('Patron Notes:').and include('Wheelchair (aisle)')
  end

  it 'prints only the house tag when the patron also has LGL tags' do
    address = FactoryBot.create(:address)
    address.address_tags.create!(tag_label: 'Wheelchair', theater: house)
    address.set_lgl_id!(4242)
    address.set_lgl_lapsed!('SYBUNT')
    attending_order_for(address)

    notes = row_for(address)[:notes]
    expect(notes).to include('Wheelchair')
    expect(notes).not_to include(AddressTag::LGL_ID)
    expect(notes).not_to include('4242')
    expect(notes).not_to include(AddressTag::LGL_LAPSED)
    expect(notes).not_to include('SYBUNT')
  end
end

# Special Requests column: the order-level request and the per-seat
# wheelchair choices (TicketOrder#seat_wheelchair_requests), one per line.
RSpec.describe HouseManagementReport, 'special requests', type: :model do
  include OverflowHoldFixtures

  before { allow(Resque).to receive(:enqueue) }

  let(:performance) { block_performance }
  let(:seats) { block_seats(performance) }

  def row_for(order)
    report = described_class.new(performance.performance_date)
    allow(report).to receive(:save_report_to_filestore)
    _headers, rows = report.create
    rows.find { |row| row[:patron_name] == order.address.full_name }
  end

  def location(role)
    seats[role].seat.location
  end

  def wheelchair_order
    seated_order(performance, seats[:w1a], seats[:r1], seats[:w1b],
                 wheelchair: [seats[:w1a]], transfer: [seats[:r1], seats[:w1b]])
  end

  def expected_seat_lines
    ["Wheelchair (no transfer): #{location(:w1a)}",
     "Wheelchair (can transfer): #{[location(:r1), location(:w1b)].sort.join(', ')}"]
  end

  it 'puts the order request and the per-seat lines in the column, joined by <br/>' do
    order = wheelchair_order
    order.update_columns(special_request: 'No stairs')

    expect(row_for(order)[:special_requests]).to eq(['No stairs', *expected_seat_lines].join('<br/>'))
  end

  it 'lists an order whose only request is per seat' do
    order = wheelchair_order
    order.update_columns(special_request: nil)

    expect(row_for(order)[:special_requests]).to eq(expected_seat_lines.join('<br/>'))
  end

  it 'keeps the three parts on separate lines when rendered as the report view does' do
    value = ['No stairs', *expected_seat_lines].join('<br/>')

    html = Rails.configuration.x.trusted_markdown.render(value)
    lines = Nokogiri::HTML.fragment(html).xpath('.//text()').map { |t| t.text.strip }.reject(&:empty?)

    expect(html.scan(%r{<br\s*/?>}).size).to eq(2), "rendered: #{html.inspect}"
    expect(lines).to eq(['No stairs', *expected_seat_lines])
  end

  describe '#special_requests_for' do
    let(:report) { described_class.new(Date.current) }

    def order_double(special_request:, member: false)
      membership = double('membership', preferred_seating: 'Aisle please')
      address = double('address', is_current_member?: member, current_membership: membership)
      double('order', special_request: special_request, address: address)
    end

    it "falls back to the member's preferred seating only when there is no request at all" do
      expect(report.special_requests_for(order_double(special_request: nil, member: true), [])).to eq('Aisle please')
      expect(report.special_requests_for(order_double(special_request: '', member: false), [])).to eq('')
    end

    it 'does not use the preferred seating when a per-seat request exists' do
      order = order_double(special_request: nil, member: true)

      expect(report.special_requests_for(order, ['Wheelchair (can transfer): A-07'])).to eq('Wheelchair (can transfer): A-07')
    end
  end
end
