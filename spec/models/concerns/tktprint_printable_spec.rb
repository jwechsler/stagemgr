# frozen_string_literal: true

require 'rails_helper'

# The reprint guard: an order is reprinted by its print_order_id only on the
# tktprint service that issued that id; anywhere else it is sent fresh.
RSpec.describe TktprintPrintable do
  let(:order) { FactoryBot.create(:ticket_order, :for_a_single_ticket) }
  let(:http) { instance_double(Net::HTTP, 'use_ssl=': nil) }
  let(:sent_requests) { [] }
  let(:hosts) { [] }

  before do
    Rails.configuration.x.tktprint = {
      'service' => 'http://user:secret@tktprint.test:3000',
      'printers' => {
        'main_box_office' => { 'label' => 'Main Box Office' },
        'second_counter' => { 'label' => 'Second Counter', 'service' => 'https://counter:pw@second.test' }
      }
    }
    allow(Net::HTTP).to receive(:new) do |host, _port|
      hosts << host
      http
    end
    allow(http).to receive(:request) do |request|
      sent_requests << request
      instance_double(Net::HTTPOK, code: '200', body: '{"id": 777}')
    end
  end

  def printed_with(print_order_id:, print_service:)
    order.update_columns(print_order_id: print_order_id, print_service: print_service)
    order.reload
  end

  def only_request
    expect(sent_requests.size).to eq(1)
    sent_requests.first
  end

  it 'reprints a legacy order (no print_service) on the default printer by its id' do
    printed_with(print_order_id: 42, print_service: nil)

    result = order.send_to_printer_api('BATCH-1', 1, TicketPrinters.default)

    expect(only_request).to be_a(Net::HTTP::Put)
    expect(only_request.path).to eq('/orders/42/reprint.json')
    expect(hosts).to eq(['tktprint.test'])
    expect(result).to eq(42)
  end

  it 'reprints a legacy order on a named printer that shares the default service' do
    printed_with(print_order_id: 42, print_service: nil)

    order.send_to_printer_api('BATCH-1', 1, TicketPrinters.find('main_box_office'))

    expect(only_request).to be_a(Net::HTTP::Put)
    expect(only_request.path).to eq('/orders/42/reprint.json')
  end

  it 'creates the order fresh on a named printer with a different service and returns the new id' do
    printed_with(print_order_id: 42, print_service: nil)

    result = order.send_to_printer_api('BATCH-1', 1, TicketPrinters.find('second_counter'))

    expect(only_request).to be_a(Net::HTTP::Post)
    expect(only_request.path).to eq('/orders.json')
    expect(hosts).to eq(['second.test'])
    expect(result).to eq(777)
  end

  it 'reprints on the printer whose handle issued the id' do
    printed_with(print_order_id: 55, print_service: 'second_counter')

    result = order.send_to_printer_api('BATCH-1', 1, TicketPrinters.find('second_counter'))

    expect(only_request).to be_a(Net::HTTP::Put)
    expect(only_request.path).to eq('/orders/55/reprint.json')
    expect(hosts).to eq(['second.test'])
    expect(result).to eq(55)
  end

  it 'creates the order fresh on the default printer when another service issued the id' do
    printed_with(print_order_id: 55, print_service: 'second_counter')

    result = order.send_to_printer_api('BATCH-1', 1, TicketPrinters.default)

    expect(only_request).to be_a(Net::HTTP::Post)
    expect(only_request.path).to eq('/orders.json')
    expect(result).to eq(777)
  end

  it 'creates the order fresh when the printer that issued the id is no longer defined' do
    printed_with(print_order_id: 55, print_service: 'removed_counter')

    result = order.send_to_printer_api('BATCH-1', 1, TicketPrinters.default)

    expect(only_request).to be_a(Net::HTTP::Post)
    expect(only_request.path).to eq('/orders.json')
    expect(result).to eq(777)
  end

  it 'creates an order with no print_order_id fresh' do
    printed_with(print_order_id: nil, print_service: nil)

    result = order.send_to_printer_api('BATCH-1', 1, TicketPrinters.find('main_box_office'))

    expect(only_request).to be_a(Net::HTTP::Post)
    expect(only_request.path).to eq('/orders.json')
    expect(result).to eq(777)
  end

  describe '#reprint_on?' do
    it 'is false without a print_order_id' do
      printed_with(print_order_id: nil, print_service: 'second_counter')

      expect(order.reprint_on?(TicketPrinters.find('second_counter'))).to be(false)
    end
  end
end
