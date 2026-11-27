require 'rails_helper'
require Rails.root.join('spec/support/overflow_hold_fixtures')

# The Tickets box's "Wheelchair in use" switch: one entry per wheelchair-capable
# seat booked (Assigned) on the order, each with a Turn on / Turn off button.
RSpec.describe 'admin/ticket_orders/_wheelchair_conversions', type: :view do
  include OverflowHoldFixtures

  before { allow(Resque).to receive(:enqueue) }

  let(:performance) { block_performance }
  let(:seats) { block_seats(performance) }

  def render_switch(order)
    render partial: 'admin/ticket_orders/wheelchair_conversions', locals: { ticket_order: TicketOrder.find(order.id) }
    Nokogiri::HTML.fragment(rendered)
  end

  it 'lists the Assigned accessible seats in location order with the right button' do
    order = seated_order(performance, seats[:w1b], seats[:w1a], seats[:p1], wheelchair: [seats[:w1a]])
    book!(seats[:r1], status: SeatAssignment::TEMPORARY, wheelchair: false, order: order)
    expected = [seats[:w1a], seats[:w1b]].sort_by { |sa| sa.seat.location.to_s }

    doc = render_switch(order)

    expect(doc.at_css('.wheelchair-switch__label').text).to eq('Wheelchair in use:')
    entries = doc.css('.wheelchair-switch__seat')
    expect(entries.map { |e| e.children.first.text.strip }).to eq(expected.map { |sa| sa.seat.location })
    expected.each_with_index do |sa, i|
      entry = entries[i]
      on = sa.id == seats[:w1a].id
      expect(entry.at_css('.wheelchair-switch__state').text).to eq(on ? 'on' : 'off')
      button = entry.at_css('.wheelchair-switch__button')
      expect(button['value'] || button.text).to eq(on ? 'Turn off' : 'Turn on')
      form = entry.at_css('form')
      expect(form['action']).to eq(set_wheelchair_admin_ticket_order_path(order))
      expect(form.at_css('input[name="_method"]')['value']).to eq('patch')
      expect(form.at_css('input[name="seat_assignment_id"]')['value']).to eq(sa.id.to_s)
      expect(form.at_css('input[name="in_use"]')['value']).to eq((!on).to_s)
    end
  end

  it 'renders nothing for an order with no accessible seat' do
    order = seated_order(performance, seats[:p1], seats[:o1])

    expect(render_switch(order).text.strip).to be_empty
    expect(rendered).not_to include('Wheelchair in use')
  end
end
