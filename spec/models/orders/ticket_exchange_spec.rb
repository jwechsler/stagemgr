require 'rails_helper'

RSpec.describe 'an exchanged ticket order' do
  it 'should have an offset payment' do
    original_order = FactoryBot.create(:ticket_order, :for_a_pair_of_tickets, :paid_with_cash)
    exchange_order = FactoryBot.create(:ticket_order)
    expect(original_order.payments.size).to eq(1)
    ticket_line_item = original_order.ticket_line_items.first.dup
    ticket_line_item.ticket_class = exchange_order.performance.ticket_class_allocations.first.ticket_class
    exchange_order.ticket_line_items << ticket_line_item
    exchange_order.exchange_and_process_from! original_order
    expect(exchange_order.payments.size).to eq(1)
    expect(original_order.payments.size).to eq(2)
    expect(original_order.status).to eq(Order::EXCHANGED)
    expect(original_order.total_paid).to eq(0.0)
    total_exchange_payments = exchange_order.payments.grep(ExchangePayment).sum(&:amount)
    expect(total_exchange_payments).to eq(12.0)
    expect(exchange_order.total_paid).to eq(12.0)
    expect(exchange_order.exchange_source_id).to eq(original_order.id)
  end
end

RSpec.describe 'exchanging a digital ticket order' do
  let(:original_order) do
    FactoryBot.create(:ticket_order, :for_a_pair_of_tickets, :paid_with_cash).tap do |order|
      offer_digital_tickets_at(order.performance.production.venue)
      order.update!(digital_ticket: true)
    end
  end
  let(:exchange_order) { FactoryBot.create(:ticket_order) }

  def offer_digital_tickets_at(venue)
    FactoryBot.create(:visit_block, :digital_ticket, location: venue.location, venues: [venue])
  end

  def exchange!
    ticket_line_item = original_order.ticket_line_items.first.dup
    ticket_line_item.ticket_class = exchange_order.performance.ticket_class_allocations.first.ticket_class
    exchange_order.ticket_line_items << ticket_line_item
    exchange_order.exchange_and_process_from!(original_order)
    exchange_order.reload
  end

  it 'starts from a digital original' do
    expect(original_order.reload.digital_ticket).to be true
  end

  it 'is digital when nothing was assigned and the new venue offers digital tickets' do
    original_order
    offer_digital_tickets_at(exchange_order.performance.production.venue)

    exchange!

    expect(exchange_order.status).to eq(Order::PROCESSED)
    expect(exchange_order.digital_ticket).to be true
    expect(exchange_order.ticket_token).to be_present
  end

  it 'stays pickup when digital_ticket = false was assigned explicitly' do
    original_order
    offer_digital_tickets_at(exchange_order.performance.production.venue)
    exchange_order.digital_ticket = false

    exchange!

    expect(exchange_order.status).to eq(Order::PROCESSED)
    expect(exchange_order.digital_ticket).to be false
  end

  it 'becomes pickup when the new venue does not offer digital tickets' do
    original_order

    exchange!

    expect(exchange_order.performance.production.venue.offers_digital_tickets?).to be false
    expect(exchange_order.status).to eq(Order::PROCESSED)
    expect(exchange_order.digital_ticket).to be false
  end

  it 'queues a ticket confirmation, with no QR attached, when the new venue has no digital tickets' do
    original_order

    exchange!

    expect(exchange_order.status).to eq(Order::PROCESSED)
    expect(exchange_order.digital_ticket).to be false
    expect(OutreachTask.where(order_id: exchange_order.id, method_symbol: 'ticket_confirmation').count).to eq(1)
    mail = OrderMailer.ticket_confirmation(exchange_order)
    expect(mail.attachments.map(&:filename)).not_to include(DigitalTicket::QR_ATTACHMENT)
    expect(mail.attachments).to be_empty
  end
end
