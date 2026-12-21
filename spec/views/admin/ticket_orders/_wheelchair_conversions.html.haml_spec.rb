require 'rails_helper'
require Rails.root.join('spec/support/overflow_hold_fixtures')

# The Tickets box's "Wheelchair" switch: one entry per featured (accessible)
# seat booked (Assigned) on the order: its state in words and a button for
# each of the other two states.
RSpec.describe 'admin/ticket_orders/_wheelchair_conversions', type: :view do
  include OverflowHoldFixtures

  before { allow(Resque).to receive(:enqueue) }

  let(:performance) { block_performance }
  let(:seats) { block_seats(performance) }

  def render_switch(order)
    render partial: 'admin/ticket_orders/wheelchair_conversions', locals: { ticket_order: TicketOrder.find(order.id) }
    Nokogiri::HTML.fragment(rendered)
  end

  def entry_for(doc, assignment)
    doc.css('.wheelchair-switch__seat').find { |e| e.children.first.text.strip == assignment.seat.location }
  end

  # Button label => the accessibility value its form posts.
  def buttons_of(entry)
    entry.css('form').to_h do |form|
      button = form.at_css('.wheelchair-switch__button')
      [button['value'] || button.text, form.at_css('input[name="accessibility"]')['value']]
    end
  end

  it 'lists the Assigned accessible seats in location order with the other two states as buttons' do
    order = seated_order(performance, seats[:w1b], seats[:w1a], seats[:r1], seats[:p1],
                         wheelchair: [seats[:w1a]], transfer: [seats[:r1]])
    book!(seats[:w2], status: SeatAssignment::TEMPORARY, wheelchair: false, order: order)
    expected = [seats[:w1a], seats[:w1b], seats[:r1]].sort_by { |sa| sa.seat.location.to_s }

    doc = render_switch(order)

    expect(doc.at_css('.wheelchair-switch__label').text).to eq('Wheelchair:')
    entries = doc.css('.wheelchair-switch__seat')
    expect(entries.map { |e| e.children.first.text.strip }).to eq(expected.map { |sa| sa.seat.location })
    expected.each do |sa|
      entry = entry_for(doc, sa)
      entry.css('form').each do |form|
        expect(form['action']).to eq(set_wheelchair_admin_ticket_order_path(order))
        expect(form.at_css('input[name="_method"]')['value']).to eq('patch')
        expect(form.at_css('input[name="seat_assignment_id"]')['value']).to eq(sa.id.to_s)
        expect(form.at_css('input[name="in_use"]')).to be_nil
      end
    end

    remain = entry_for(doc, seats[:w1a])
    expect(remain.at_css('.wheelchair-switch__state').text).to eq('remains in wheelchair')
    expect(buttons_of(remain)).to eq('Transfers' => 'transfer', 'Not in use' => '')

    transfer = entry_for(doc, seats[:r1])
    expect(transfer.at_css('.wheelchair-switch__state').text).to eq('transfers to seat')
    expect(buttons_of(transfer)).to eq('Remains in chair' => 'wheelchair', 'Not in use' => '')

    off = entry_for(doc, seats[:w1b])
    expect(off.at_css('.wheelchair-switch__state').text).to eq('not in use')
    expect(buttons_of(off)).to eq('Remains in chair' => 'wheelchair', 'Transfers' => 'transfer')
  end

  it 'renders each state change as a submit button element with the switch class' do
    order = seated_order(performance, seats[:w1a], seats[:p1], wheelchair: [seats[:w1a]])

    doc = render_switch(order)

    expect(doc.css('input[type="submit"]')).to be_empty
    forms = entry_for(doc, seats[:w1a]).css('form.wheelchair-switch__form')
    expect(forms.size).to eq(2)
    forms.each do |form|
      button = form.at_css('button')
      expect(button['type']).to eq('submit')
      expect(button['class']).to eq('button tiny wheelchair-switch__button')
    end
    expect(forms.map { |f| f.at_css('button').text }).to eq(['Transfers', 'Not in use'])
  end

  it 'renders the control for an order whose only featured seat is overflow' do
    order = seated_order(performance, seats[:p1], seats[:o1])

    doc = render_switch(order)

    expect(doc.css('.wheelchair-switch__seat').map { |e| e.children.first.text.strip })
      .to eq([seats[:o1].seat.location])
    expect(buttons_of(entry_for(doc, seats[:o1]))).to eq('Remains in chair' => 'wheelchair', 'Transfers' => 'transfer')
  end

  it 'renders nothing for an order with only plain seats' do
    order = seated_order(performance, seats[:p1], seats[:p2])

    expect(render_switch(order).text.strip).to be_empty
    expect(rendered).not_to include('Wheelchair')
  end
end
