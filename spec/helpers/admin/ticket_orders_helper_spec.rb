require 'rails_helper'
require Rails.root.join('spec/support/digital_ticket_orders')

RSpec.describe Admin::TicketOrdersHelper, type: :helper do
  include_context 'digital ticket orders'

  around { |example| travel_to(door_noon) { example.run } }

  let(:device) { FactoryBot.create(:scanner_device, name: 'North door') }

  describe '#ticket_order_fulfillment_line' do
    it 'is nil for an order that was never fulfilled' do
      expect(helper.ticket_order_fulfillment_line(door_order)).to be_nil
    end

    it 'names the digital channel, the time and the admitting device for a scanned order' do
      order = door_order
      outcome = DigitalTicket::Scan.call(device: device, code: order.ticket_token)
      order.reload

      expect(outcome.result).to eq(TicketScan::ADMITTED)
      expect(order.fulfilled_via).to eq('digital')
      expect(helper.ticket_order_fulfillment_line(order)).to eq(
        "Fulfilled: Digital ticket, #{order.fulfilled_at.to_formatted_s(:short_date_and_time)} (North door)"
      )
    end

    it 'names the paper channel and time with no device' do
      order = door_order(digital: false)
      order.update_columns(status: Order::FULFILLED, fulfilled_via: 'paper', fulfilled_at: Time.current)
      order.reload

      expect(helper.ticket_order_fulfillment_line(order)).to eq(
        "Fulfilled: Paper ticket, #{order.fulfilled_at.to_formatted_s(:short_date_and_time)}"
      )
    end

    it 'names the channel without a time when fulfilled_at is nil' do
      order = door_order
      order.update_columns(status: Order::FULFILLED, fulfilled_via: 'digital', fulfilled_at: nil)

      expect(helper.ticket_order_fulfillment_line(order.reload)).to eq('Fulfilled: Digital ticket')
    end

    it 'reads "Was fulfilled" for an Unclaimed order' do
      order = door_order(digital: false)
      order.update_columns(status: Order::UNCLAIMED, fulfilled_via: 'paper', fulfilled_at: nil)

      expect(helper.ticket_order_fulfillment_line(order.reload)).to eq('Was fulfilled: Paper ticket')
    end
  end

  describe '#show_fulfillment_line?' do
    let(:scan) { FactoryBot.build(:ticket_scan, scanner_device: device) }

    def fulfilled_order(status:, via:)
      order = door_order(digital: via == 'digital')
      order.update_columns(status: status, fulfilled_via: via, fulfilled_at: Time.current)
      order.reload
    end

    it 'is false for an order fulfilled digitally whose scans are listed' do
      order = fulfilled_order(status: Order::FULFILLED, via: 'digital')

      expect(helper.show_fulfillment_line?(order, [scan])).to be(false)
    end

    it 'is true for an order fulfilled digitally with no scans listed' do
      order = fulfilled_order(status: Order::FULFILLED, via: 'digital')

      expect(helper.show_fulfillment_line?(order, [])).to be(true)
    end

    it 'is true for a paper-fulfilled order even when it has scans' do
      order = fulfilled_order(status: Order::FULFILLED, via: 'paper')

      expect(helper.show_fulfillment_line?(order, [scan])).to be(true)
    end

    it 'is true for an Unclaimed order that was fulfilled digitally' do
      order = fulfilled_order(status: Order::UNCLAIMED, via: 'digital')

      expect(helper.show_fulfillment_line?(order, [scan])).to be(true)
    end
  end

  describe '#ticket_order_recent_scans' do
    let(:order) { door_order }

    it 'lists the order scans newest first' do
      oldest = FactoryBot.create(:ticket_scan, scanner_device: device, order: order, scanned_at: 3.minutes.ago)
      newest = FactoryBot.create(:ticket_scan, scanner_device: device, order: order, scanned_at: 1.minute.ago)
      middle = FactoryBot.create(:ticket_scan, scanner_device: device, order: order, scanned_at: 2.minutes.ago,
                                               result: TicketScan::ALREADY_ADMITTED)

      expect(helper.ticket_order_recent_scans(order).to_a).to eq([newest, middle, oldest])
    end

    it 'is capped at ORDER_PAGE_SCAN_LIMIT' do
      stub_const('Admin::TicketOrdersHelper::ORDER_PAGE_SCAN_LIMIT', 2)
      scans = (1..3).map do |minutes|
        FactoryBot.create(:ticket_scan, scanner_device: device, order: order, scanned_at: minutes.minutes.ago)
      end

      expect(helper.ticket_order_recent_scans(order).to_a).to eq(scans.first(2))
    end

    it 'leaves out scans of other orders' do
      FactoryBot.create(:ticket_scan, scanner_device: device, order: door_order(date: door_date + 1.day))

      expect(helper.ticket_order_recent_scans(order)).to be_empty
    end
  end
end
