require 'rails_helper'
require Rails.root.join('spec/support/digital_ticket_orders')

# The day's digital tickets for the scanner app's offline list, each listed by
# the digest of its token, never the token itself.
RSpec.describe DigitalTicket::DoorList do
  include_context 'digital ticket orders'

  around { |example| travel_to(door_noon) { example.run } }

  let(:performance) { door_performance(regular_production) }

  def list
    described_class.for(door_date)
  end

  def entry_for(order, from: list)
    from[:tickets].find { |ticket| ticket[:order_id] == order.id }
  end

  def count_queries(&block)
    count = 0
    counter = lambda do |*, payload|
      count += 1 unless payload[:name] == 'SCHEMA' || payload[:sql].match?(/\A\s*(BEGIN|COMMIT|ROLLBACK|SAVEPOINT|RELEASE)/i)
    end
    ActiveSupport::Notifications.subscribed(counter, 'sql.active_record', &block)
    count
  end

  it 'lists each order with a token by its door status' do
    ready = door_order(performance: performance)
    used = door_order(performance: performance)
    used.update!(status: Order::FULFILLED, fulfilled_via: 'digital', fulfilled_at: Time.current)
    pickup = door_order(performance: performance)
    pickup.switch_to_pickup!
    refunded = door_order(performance: performance)
    refunded.update_column(:status, Order::REFUNDED)

    result = list

    expect(result[:tickets].map { |t| [t[:order_id], t[:status]] }).to contain_exactly(
      [ready.id, 'ready'], [used.id, 'used'], [pickup.id, 'see_box_office'], [refunded.id, 'not_valid']
    )
    expect(result[:date]).to eq(door_date.iso8601)
  end

  it 'leaves out orders without a token and orders for another date' do
    pickup_only = door_order(performance: performance, digital: false)
    expect(pickup_only.ticket_token).to be_nil
    other_day = door_order(date: door_date + 1.day)

    order_ids = list[:tickets].pluck(:order_id)

    expect(order_ids).not_to include(pickup_only.id, other_day.id)
  end

  it 'lists the token digest and never the token' do
    order = door_order(performance: performance)

    result = list

    expect(entry_for(order, from: result)[:token_digest]).to eq(Digest::SHA256.hexdigest(order.ticket_token))
    expect(result.to_json).not_to include(order.ticket_token)
  end

  it 'gives seats for a reserved order and a count for general admission' do
    general = door_order(performance: performance)
    reserved = reserved_door_order
    seats = reserved.seats.map { |sa| sa.seat.location }.sort

    result = list

    expect(entry_for(general, from: result)).to include(seating: 'general', ticket_count: 2,
                                                        holder_name: 'Test Customer')
    expect(entry_for(reserved, from: result)).to include(seating: 'reserved', seats: seats)
  end

  it 'summarises each performance with its digital and admitted counts' do
    door_order(performance: performance)
    admitted = door_order(performance: performance)
    DigitalTicket::Scan.call(device: FactoryBot.create(:scanner_device), code: admitted.ticket_token)

    entry = list[:performances].find { |p| p[:id] == performance.id }

    expect(entry).to include(production: 'Regular Play', performance_at: performance.reload.performance_at.iso8601,
                             venue: door_venue.name)
    expect(entry[:counts]).to eq(digital_orders: 2, admitted: 1)
  end

  it 'runs the same number of queries for one order as for three' do
    door_order(performance: performance)
    one = count_queries { list }

    2.times { door_order(performance: performance) }
    three = count_queries { list }

    expect(list[:tickets].size).to eq(3)
    expect(three).to eq(one)
  end

  describe 'with a pretend time set' do
    let(:pretend_date) { door_date + 90.days }
    let(:pretend_time) { Time.zone.local(pretend_date.year, pretend_date.month, pretend_date.day, 13) }

    before { allow(DigitalTicket).to receive(:pretend_time).and_return(pretend_time) }

    it "is the pretend date's list, leaving out the real today's" do
      pretend_performance = door_performance(regular_production, date: pretend_date)
      pretend_order = door_order(performance: pretend_performance)
      today_order = door_order(performance: performance)

      result = described_class.for

      expect(result[:date]).to eq(pretend_date.iso8601)
      expect(result[:tickets].pluck(:order_id)).to include(pretend_order.id)
      expect(result[:tickets].pluck(:order_id)).not_to include(today_order.id)
      expect(result[:performances].pluck(:id)).to include(pretend_performance.id)
      expect(result[:performances].pluck(:id)).not_to include(performance.id)
    end

    it 'carries the pretend time as ISO 8601' do
      result = described_class.for

      expect(result[:pretend_time]).to eq(pretend_time.iso8601)
      expect(Time.iso8601(result[:pretend_time])).to eq(pretend_time)
    end
  end

  it 'has no pretend_time key and is for today when no pretend time is set' do
    expect(DigitalTicket.pretend_time).to be_nil

    result = described_class.for

    expect(result).not_to have_key(:pretend_time)
    expect(result[:date]).to eq(Date.current.iso8601)
  end
end
