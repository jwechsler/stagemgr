require 'rails_helper'
require Rails.root.join('spec/support/overflow_hold_fixtures')

# Seats sharing a block code form a block. While a wheelchair or removable seat
# in a block is booked with a wheelchair (Assigned or Releasing, never a cart),
# the block's Available overflow seats are held by the house (N/A); otherwise
# they are Available. An overflow seat a patron already has is a conflict.
RSpec.describe OverflowHold do
  include OverflowHoldFixtures

  before { allow(Resque).to receive(:enqueue) }

  let(:performance) { block_performance }
  let(:seats) { block_seats(performance) }

  def statuses
    seats.transform_values { |sa| status_of(sa) }
  end

  def available_except(changes)
    seats.keys.index_with { SeatAssignment::AVAILABLE }.merge(changes)
  end

  def wheelchair_on(performance, seat)
    seated_order(performance, seat, wheelchair: [seat])
  end

  describe '.sync' do
    it 'changes nothing and returns an empty result when no block is in use' do
      result = described_class.sync(performance.id)

      expect(result.held + result.released + result.conflicts).to be_empty
      expect(result).not_to be_changed
      expect(statuses.values.uniq).to eq([SeatAssignment::AVAILABLE])
    end

    it 'holds the overflow seat of a block whose wheelchair seat is Assigned with the flag' do
      book!(seats[:w1a])

      result = described_class.sync(performance.id)

      expect(result.held.map(&:id)).to eq([seats[:o1].id])
      expect(result.released).to be_empty
      expect(statuses).to eq(available_except(w1a: SeatAssignment::ASSIGNED, o1: SeatAssignment::BROKEN))
      expect(seats[:o1].reload).to be_house_held
    end

    it 'holds the block for a removable seat booked with a wheelchair' do
      book!(seats[:r1])

      expect(described_class.sync(performance.id).held.map(&:id)).to eq([seats[:o1].id])
    end

    it 'does not hold for an Assigned accessible seat without the wheelchair flag' do
      book!(seats[:w1a], wheelchair: false)

      expect(described_class.sync(performance.id)).not_to be_changed
      expect(status_of(seats[:o1])).to eq(SeatAssignment::AVAILABLE)
    end

    it 'does not hold for a wheelchair seat that is only in a cart (Held)' do
      book!(seats[:w1a], status: SeatAssignment::TEMPORARY)

      expect(described_class.sync(performance.id)).not_to be_changed
      expect(status_of(seats[:o1])).to eq(SeatAssignment::AVAILABLE)
    end

    it 'holds for a wheelchair seat that is Releasing (Change Seating in progress)' do
      book!(seats[:w1a], status: SeatAssignment::RELEASING)

      expect(described_class.sync(performance.id).held.map(&:id)).to eq([seats[:o1].id])
    end

    it 'holds every overflow seat of a block in use' do
      seats[:p1].seat.update!(feature: Seat::OVERFLOW, block_code: 'W1')
      book!(seats[:w1a])

      expect(described_class.sync(performance.id).held.map(&:id)).to match_array([seats[:o1].id, seats[:p1].id])
      expect(statuses).to eq(available_except(w1a: SeatAssignment::ASSIGNED, o1: SeatAssignment::BROKEN,
                                              p1: SeatAssignment::BROKEN))
    end

    it 'releases the hold once the wheelchair seat is freed' do
      book!(seats[:w1a])
      described_class.sync(performance.id)
      seats[:w1a].update_columns(status: SeatAssignment::AVAILABLE, order_uuid: nil, accessibility: nil)

      result = described_class.sync(performance.id)

      expect(result.released.map(&:id)).to eq([seats[:o1].id])
      expect(result.held).to be_empty
      expect(status_of(seats[:o1])).to eq(SeatAssignment::AVAILABLE)
    end

    it 'keeps the hold while another wheelchair seat in the block is still in use' do
      book!(seats[:w1a])
      book!(seats[:w1b])
      described_class.sync(performance.id)
      seats[:w1a].update_columns(status: SeatAssignment::AVAILABLE, order_uuid: nil, accessibility: nil)

      expect(described_class.sync(performance.id)).not_to be_changed
      expect(status_of(seats[:o1])).to eq(SeatAssignment::BROKEN)
    end

    {
      'Assigned to another order' => SeatAssignment::ASSIGNED,
      'Held in a cart' => SeatAssignment::TEMPORARY,
      'Releasing' => SeatAssignment::RELEASING
    }.each do |label, status|
      it "leaves an overflow seat #{label} alone and reports it as a conflict" do
        uuid = SecureRandom.uuid
        book!(seats[:o1], status: status, wheelchair: false, uuid: uuid)
        book!(seats[:w1a])

        result = described_class.sync(performance.id)

        expect(result.conflicts.map(&:id)).to eq([seats[:o1].id])
        expect(result).not_to be_changed
        expect(seats[:o1].reload).to have_attributes(status: status, order_uuid: uuid)
      end
    end

    it 'is idempotent' do
      book!(seats[:w1a])
      described_class.sync(performance.id)
      before = statuses

      result = described_class.sync(performance.id)

      expect(result).not_to be_changed
      expect(result.held + result.released).to be_empty
      expect(statuses).to eq(before)
    end

    it 'releases a stale N/A on a seat that is not an overflow seat in a block' do
      seats[:p1].update_columns(status: SeatAssignment::BROKEN)

      expect(described_class.sync(performance.id).released.map(&:id)).to eq([seats[:p1].id])
      expect(status_of(seats[:p1])).to eq(SeatAssignment::AVAILABLE)
    end

    it 'releases the N/A of an overflow seat retagged as a plain seat while its block is in use' do
      book!(seats[:w1a])
      described_class.sync(performance.id)
      seats[:o1].seat.update!(feature: nil, block_code: nil)

      expect(described_class.sync(performance.id).released.map(&:id)).to eq([seats[:o1].id])
      expect(status_of(seats[:o1])).to eq(SeatAssignment::AVAILABLE)
    end

    it 'accepts an array of ids with nils and merges the results' do
      other = block_performance
      other_seats = block_seats(other)
      book!(seats[:w1a])
      book!(other_seats[:w2])

      result = described_class.sync([performance.id, nil, other.id, performance.id])

      expect(result.held.map(&:id)).to match_array([seats[:o1].id, other_seats[:o2].id])
    end

    it 'returns an empty result for nil or an empty list' do
      expect(described_class.sync(nil)).not_to be_changed
      expect(described_class.sync([])).not_to be_changed
    end

    it 'returns an empty result without touching a performance that has no block seats' do
      plain = FactoryBot.create(:reserved_seating, performance_date: Date.current + 3.days)
      SeatAssignment.available_seat_assignments(plain)
      stamps = SeatAssignment.where(performance_id: plain.id).order(:id).pluck(:id, :status, :updated_at)
      expect(Resque).not_to receive(:enqueue).with(CalculateHouseCountsJob, anything)

      result = described_class.sync(plain.id)

      expect(result.held + result.released + result.conflicts).to be_empty
      expect(SeatAssignment.where(performance_id: plain.id).order(:id).pluck(:id, :status, :updated_at)).to eq(stamps)
    end

    it 'queues a house count refresh for the performance when something changed' do
      book!(seats[:w1a])
      expect(Resque).to receive(:enqueue).with(CalculateHouseCountsJob, performance.id).once

      described_class.sync(performance.id)
    end

    it 'queues no house count refresh when nothing changed' do
      book!(seats[:w1a])
      described_class.sync(performance.id)
      expect(Resque).not_to receive(:enqueue).with(CalculateHouseCountsJob, anything)

      described_class.sync(performance.id)
    end
  end

  describe '.conflicts_for and .held_for' do
    it 'return only the overflow seats in the blocks of the order wheelchair seats, sorted by location' do
      seats[:p1].seat.update!(feature: Seat::OVERFLOW, block_code: 'W1')
      book!(seats[:p1], wheelchair: false)
      book!(seats[:o2], wheelchair: false)
      book!(seats[:w2])
      order = wheelchair_on(performance, seats[:w1a])
      described_class.sync(performance.id)

      expect(described_class.held_for(order).map(&:id)).to eq([seats[:o1].id])
      expect(described_class.conflicts_for(order).map(&:id)).to eq([seats[:p1].id])
    end

    it 'sorts the held seats by location' do
      seats[:p2].seat.update!(feature: Seat::OVERFLOW, block_code: 'W1')
      seats[:p1].seat.update!(feature: Seat::OVERFLOW, block_code: 'W1')
      order = wheelchair_on(performance, seats[:w1a])
      described_class.sync(performance.id)
      expected = [seats[:o1], seats[:p1], seats[:p2]].sort_by { |sa| [sa.seat.location.to_s, sa.id] }.map(&:id)

      expect(described_class.held_for(order).map(&:id)).to eq(expected)
    end

    it 'are empty for an order with no wheelchair seat' do
      book!(seats[:w1a])
      book!(seats[:o2], wheelchair: false)
      book!(seats[:w2])
      described_class.sync(performance.id)
      order = seated_order(performance, seats[:p1])

      expect(described_class.held_for(order)).to be_empty
      expect(described_class.conflicts_for(order)).to be_empty
    end
  end

  describe 'through the entry points that change seats' do
    it 'holds the overflow seat when a cart with a wheelchair seat is saved as an order' do
      cart = bare_order(performance)
      book!(seats[:w1a], status: SeatAssignment::TEMPORARY, order: cart)

      SeatAssignment.assign_seats_to_saved_order(cart.uuid)

      expect(seats[:w1a].reload).to have_attributes(status: SeatAssignment::ASSIGNED, order_id: cart.id)
      expect(status_of(seats[:o1])).to eq(SeatAssignment::BROKEN)
    end

    it 'releases the hold when SeatRelease frees the order' do
      order = wheelchair_on(performance, seats[:w1a])
      described_class.sync(performance.id)
      expect(status_of(seats[:o1])).to eq(SeatAssignment::BROKEN)

      SeatRelease.new(order).apply!

      expect(status_of(seats[:w1a])).to eq(SeatAssignment::AVAILABLE)
      expect(status_of(seats[:o1])).to eq(SeatAssignment::AVAILABLE)
    end

    it 'holds an overflow seat from an expired cart instead of putting it on sale' do
      book!(seats[:w1a])
      book!(seats[:o1], status: SeatAssignment::TEMPORARY, wheelchair: false)
      seats[:o1].update_columns(updated_at: 1.day.ago)

      SeatAssignment.release_expired_temporary_holds

      expect(seats[:o1].reload).to have_attributes(status: SeatAssignment::BROKEN, order_uuid: nil)
    end

    it 'puts an overflow seat from an expired cart back on sale when its block is not in use' do
      book!(seats[:o1], status: SeatAssignment::TEMPORARY, wheelchair: false)
      seats[:o1].update_columns(updated_at: 1.day.ago)

      SeatAssignment.release_expired_temporary_holds

      expect(status_of(seats[:o1])).to eq(SeatAssignment::AVAILABLE)
    end

    it 'releases the hold when the wheelchair seat is unassigned from its order' do
      order = wheelchair_on(performance, seats[:w1a])
      described_class.sync(performance.id)

      seats[:w1a].reload.unassign_from_order(order.uuid)

      expect(status_of(seats[:o1])).to eq(SeatAssignment::AVAILABLE)
    end

    it 'refuses to put a house-held seat in a cart' do
      book!(seats[:w1a])
      described_class.sync(performance.id)
      uuid = SecureRandom.uuid

      expect(seats[:o1].reload.assign_to_order(uuid)).to be(false)
      expect(seats[:o1].reload).to have_attributes(status: SeatAssignment::BROKEN, order_uuid: nil)
    end
  end

  describe 'Change Seating' do
    def begin_reseat(order, from, to)
      from.reload.begin_release_from_order(order.uuid)
      expect(to.reload.assign_to_order(order.uuid, 999, 0, nil)).to be(true)
    end

    let!(:order) { wheelchair_on(performance, seats[:w1a]) }

    before { described_class.sync(performance.id) }

    it 'carries the wheelchair request to a new accessible seat and moves the hold to its block' do
      begin_reseat(order, seats[:w1a], seats[:w2])

      expect(SeatAssignment.reseating_commit(order.uuid)).to eq('success')

      expect(seats[:w2].reload).to have_attributes(status: SeatAssignment::ASSIGNED, accessibility: SeatAssignment::WHEELCHAIR)
      expect(seats[:w1a].reload).to have_attributes(status: SeatAssignment::AVAILABLE, accessibility: nil)
      expect(status_of(seats[:o1])).to eq(SeatAssignment::AVAILABLE)
      expect(status_of(seats[:o2])).to eq(SeatAssignment::BROKEN)
    end

    it 'drops the wheelchair request on a plain seat and releases the hold' do
      begin_reseat(order, seats[:w1a], seats[:p1])

      expect(SeatAssignment.reseating_commit(order.uuid)).to eq('success')

      expect(seats[:p1].reload).to have_attributes(status: SeatAssignment::ASSIGNED, accessibility: nil)
      expect(status_of(seats[:o1])).to eq(SeatAssignment::AVAILABLE)
      expect(status_of(seats[:o2])).to eq(SeatAssignment::AVAILABLE)
    end

    it 'keeps the hold while the reseat is in progress' do
      begin_reseat(order, seats[:w1a], seats[:w2])

      expect(described_class.sync(performance.id)).not_to be_changed
      expect(status_of(seats[:w1a])).to eq(SeatAssignment::RELEASING)
      expect(status_of(seats[:o1])).to eq(SeatAssignment::BROKEN)
      expect(status_of(seats[:o2])).to eq(SeatAssignment::AVAILABLE)
    end

    it 'leaves the hold in place on rollback' do
      begin_reseat(order, seats[:w1a], seats[:w2])

      SeatAssignment.reseating_rollback(order.uuid)

      expect(status_of(seats[:w1a])).to eq(SeatAssignment::ASSIGNED)
      expect(status_of(seats[:w2])).to eq(SeatAssignment::AVAILABLE)
      expect(status_of(seats[:o1])).to eq(SeatAssignment::BROKEN)
      expect(status_of(seats[:o2])).to eq(SeatAssignment::AVAILABLE)
    end
  end

  describe 'seat counts' do
    let!(:order) { wheelchair_on(performance, seats[:w1a]) }

    it 'counts house-held seats on the performance' do
      expect(performance.house_held_seats).to eq(0)
      described_class.sync(performance.id)

      expect(performance.house_held_seats).to eq(1)
    end

    it 'takes held seats off the seats left but not off the seats occupied' do
      left = performance.number_of_seats_left
      available = performance.seats_available
      held = performance.seats_held
      occupied = performance.seats_occupied

      described_class.sync(performance.id)

      expect(performance.number_of_seats_left).to eq(left - 1)
      expect(performance.seats_available).to eq(available - 1)
      expect(performance.seats_held).to eq(held)
      expect(performance.seats_occupied).to eq(occupied)
      expect(performance.number_of_seats_left).to eq(performance.production.capacity - occupied - 1)
    end

    it 'counts house-held seats as held in the house count' do
      before = HouseCount.new(performance: performance).tap(&:calculate)
      described_class.sync(performance.id)

      house_count = HouseCount.new(performance: performance).tap(&:calculate)

      expect(house_count.held_seats).to eq(before.held_seats + 1)
      expect(house_count.available_seats).to eq(performance.seats_available)
      expect(house_count.available_seats).to eq(before.available_seats - 1)
      expect(house_count.sellable_seats).to eq(house_count.total_seats - house_count.held_seats)
    end
  end

  describe 'Performance#house_held_seats for general admission' do
    it 'is zero without querying seat assignments' do
      ga = FactoryBot.create(:general_admission, performance_date: Date.current)
      ga.production
      queries = []
      callback = ->(*, payload) { queries << payload[:sql] }

      held = ActiveSupport::Notifications.subscribed(callback, 'sql.active_record') { ga.house_held_seats }

      expect(held).to eq(0)
      expect(queries.grep(/seat_assignments/)).to be_empty
    end
  end
end
