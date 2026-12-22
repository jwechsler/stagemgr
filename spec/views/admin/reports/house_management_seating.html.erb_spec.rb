require 'rails_helper'
require Rails.root.join('spec/support/hostile_text')

# The whole path: orders in the database, through HouseManagementReport, to the
# printed page. Patron text is inert; the report's own markup still renders.
RSpec.describe 'admin/reports/house_management_seating', type: :view do
  include HostileText

  let!(:house) { Theater.default_theater || FactoryBot.create(:theater, theater_class: Theater::DEFAULT) }
  let(:address) { FactoryBot.create(:address) }
  let(:order) do
    FactoryBot.create(:ticket_order, :for_a_single_ticket, address: address).tap do |order|
      order.update_columns(status: Order::FULFILLED)
    end
  end

  def render_report
    date = order.performance.performance_date
    report = HouseManagementReport.new(date)
    allow(report).to receive(:save_report_to_filestore)
    _headers, rows = report.create
    assign(:date, date)
    assign(:report_data, rows)
    render template: 'admin/reports/house_management_seating'
    rendered
  end

  # The inner HTML of the only row's cell under the given column heading.
  def cell(heading)
    doc = Nokogiri::HTML(render_report)
    index = doc.css('th').map(&:text).index(heading)
    rows = doc.css('td').each_slice(doc.css('th').size).to_a
    expect(rows.size).to eq(1)
    rows.first[index]
  end

  it 'prints a hostile special request, notes and patron name as text' do
    address.update_columns(first_name: HostileText::SCRIPT, last_name: HostileText::IMAGE,
                           full_name: HostileText::HOSTILE)
    order.update_columns(special_request: HostileText::HOSTILE, notes: HostileText::HOSTILE)

    expect_inert(render_report, times: 3)
  end

  it 'prints ordinary punctuation as typed, escaped once' do
    address.update_columns(full_name: HostileText::ORDINARY)
    order.update_columns(special_request: HostileText::ORDINARY, notes: HostileText::ORDINARY)

    expect_escaped_once(render_report, times: 3)
  end

  it 'does not turn typed markdown into a link' do
    link = '[click](javascript:alert(1))'
    order.update_columns(special_request: link, notes: link)

    html = render_report

    expect(Nokogiri::HTML(html).css('a')).to be_empty
    expect_inert(html, typed: link, times: 2)
  end

  it 'prints hostile preferred seating, copied from a membership order, as text' do
    order.update_columns(special_request: nil)
    membership = instance_double(Membership, preferred_seating: HostileText::HOSTILE)
    allow_any_instance_of(Address).to receive_messages(is_current_member?: true, current_membership: membership)

    expect_inert(cell('Special Requests').to_html)
  end

  it 'prints a hostile tag as text inside the italics the report adds' do
    address.address_tags.create!(tag_label: HostileText::SCRIPT, tag_value: HostileText::IMAGE, theater: house)

    notes = cell('Notes')

    expect_inert(notes.to_html, typed: "#{HostileText::SCRIPT} (#{HostileText::IMAGE})")
    expect(notes.at_css('i > font').text).to eq("#{HostileText::SCRIPT} (#{HostileText::IMAGE})")
  end

  it 'keeps the line breaks and italics the report adds' do
    address.address_tags.create!(tag_label: 'Wheelchair', tag_value: 'aisle', theater: house)
    allow_any_instance_of(Address).to receive(:vip?).and_return(true)
    allow_any_instance_of(TicketOrder).to receive(:seat_assignments).and_return('A-1, A-2')
    order.update_columns(notes: HostileText::ORDINARY)

    notes = cell('Notes')

    expect(notes.css('br').size).to eq(3)
    expect(notes.css('i > font').map(&:text)).to eq(['Wheelchair (aisle)', 'A-1, A-2'])
    expect(notes.xpath('.//text()').map { |t| t.text.strip }.reject(&:empty?))
      .to eq(['VIP', HostileText::ORDINARY, 'Patron Notes:', 'Wheelchair (aisle)', 'Seating:', 'A-1, A-2'])
  end

  it 'separates the order request from the per-seat requests with a line break' do
    allow_any_instance_of(TicketOrder).to receive(:seat_wheelchair_requests)
      .and_return(['Wheelchair (can transfer): A-07'])
    order.update_columns(special_request: 'No stairs')

    expect(cell('Special Requests').inner_html).to eq('No stairs<br>Wheelchair (can transfer): A-07')
  end

  it 'keeps blank lines in notes as paragraphs' do
    order.update_columns(notes: "First\r\n\r\nSecond")

    expect(cell('Notes').css('p').map(&:text)).to eq(%w[First Second])
  end

  it 'renders markdown in staff notes, but not in a special request' do
    text = '**VIP guest** see https://example.com/seating'
    order.update_columns(notes: text, special_request: text)

    expect(cell('Notes').at_css('strong').text).to eq('VIP guest')
    expect(cell('Notes').at_css('a')['href']).to eq('https://example.com/seating')
    expect(cell('Special Requests').css('strong, a')).to be_empty
    expect(cell('Special Requests').text).to include(text)
  end
end
