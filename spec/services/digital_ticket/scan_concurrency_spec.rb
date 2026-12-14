require 'rails_helper'
require Rails.root.join('spec/support/digital_ticket_orders')

# Two phones scanning one code at the same moment: the scan locks the order's
# row before deciding, so the second waits for the first to commit, re-reads
# a Fulfilled order and answers already admitted.
#
# Each thread needs its own committed view of the data, so this runs outside
# the per-example transaction (:concurrent_db) and deletes what it created.
module ScanRace
  THREAD_JOIN_TIMEOUT = 30
end

RSpec.describe DigitalTicket::Scan, 'from two phones at once', :concurrent_db do
  self.use_transactional_tests = false

  include ConcurrentDbSnapshot

  include_context 'digital ticket orders'

  # The snapshot trims tables by id; the two id-less join rows this setup
  # writes (the digital block's venue, the patron's production) go first.
  around do |example|
    with_db_snapshot do
      travel_to(door_noon) { example.run }
    ensure
      remove_join_rows
    end
  end

  def remove_join_rows
    connection = ActiveRecord::Base.connection
    connection.execute("DELETE FROM visit_blocks_venues WHERE visit_block_id = #{door_digital_block.id.to_i}")
    connection.execute("DELETE FROM addresses_productions WHERE address_id = #{door_address.id.to_i}")
  end

  # Each scan runs on its own connection, released together at a barrier.
  def race(order, devices)
    barrier = Concurrent::CyclicBarrier.new(devices.size)
    threads = devices.map do |device|
      Thread.new do
        ActiveRecord::Base.connection_pool.with_connection do
          barrier.wait
          described_class.call(device: device, code: order.ticket_token).result
        rescue StandardError => e
          e
        end
      end
    end
    threads.map { |t| t.join(ScanRace::THREAD_JOIN_TIMEOUT)&.value || :timed_out }
  end

  it 'admits exactly once' do
    order = door_order
    devices = [FactoryBot.create(:scanner_device, name: 'North Door'),
               FactoryBot.create(:scanner_device, name: 'South Door')]

    results = race(order, devices)

    expect(results).to contain_exactly(TicketScan::ADMITTED, TicketScan::ALREADY_ADMITTED)
    expect(order.reload.status).to eq(Order::FULFILLED)
    expect(TicketScan.where(order_id: order.id).count).to eq(2)
  end
end
