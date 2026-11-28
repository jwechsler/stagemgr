require 'rails_helper'
require Rails.root.join('spec/support/overflow_hold_fixtures')

# Seats sharing a block code form a block. While a wheelchair or removable seat
# in a block is booked with a wheelchair (Assigned or Releasing, never a cart),
# the block's Available overflow seats are held by the house (N/A); otherwise
# they are Available. An overflow seat a patron already has stays theirs and
# another seat of the block is held instead; with none free, it is a conflict.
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
      it "leaves an overflow seat #{label} alone and holds the nearest seat of the block instead" do
        label_block!(seats)
        uuid = SecureRandom.uuid
        book!(seats[:o1], status: status, wheelchair: false, uuid: uuid)
        book!(seats[:w1a])

        result = described_class.sync(performance.id)

        expect(result.held.map(&:id)).to eq([seats[:r1].id])
        expect(result.conflicts).to be_empty
        expect(seats[:o1].reload).to have_attributes(status: status, order_uuid: uuid)
        expect(statuses).to eq(available_except(w1a: SeatAssignment::ASSIGNED, o1: status, r1: SeatAssignment::BROKEN))
      end

      it "leaves an overflow seat #{label} alone and reports it as the conflict when the block has no free seat" do
        uuid = SecureRandom.uuid
        book!(seats[:o1], status: status, wheelchair: false, uuid: uuid)
        book!(seats[:w1b], wheelchair: false)
        book!(seats[:r1], wheelchair: false)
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
      # Block W1 has no free seat to substitute for p1, so p1 is the conflict.
      book!(seats[:w1b], wheelchair: false)
      book!(seats[:r1], wheelchair: false)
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

RSpec.describe OverflowHold, '.conflict_line' do
  include OverflowHoldFixtures

  before { allow(Resque).to receive(:enqueue) }

  let(:performance) { block_performance }
  let(:seats) { block_seats(performance) }
  let(:location) { seats[:o1].seat.location }

  it 'words a seat in a cart with no order row' do
    book!(seats[:o1], status: SeatAssignment::TEMPORARY, wheelchair: false)

    expect(described_class.conflict_line(seats[:o1].reload))
      .to eq("Overflow seat #{location} is in another patron's cart. Reseat that patron if they buy it.")
  end

  it 'words a seat being picked on an order' do
    order = bare_order(performance)
    book!(seats[:o1], status: SeatAssignment::TEMPORARY, wheelchair: false, order: order)

    expect(described_class.conflict_line(seats[:o1].reload))
      .to eq("Overflow seat #{location} is being picked on order ##{order.id}. Reseat that patron if they keep it.")
  end

  it 'words a seat booked on an order' do
    order = seated_order(performance, seats[:o1])

    expect(described_class.conflict_line(seats[:o1].reload))
      .to eq("Overflow seat #{location} is already booked on order ##{order.id}. Reseat that patron.")
  end

  it 'words a booked seat with no order row' do
    book!(seats[:o1], wheelchair: false)

    expect(described_class.conflict_line(seats[:o1].reload))
      .to eq("Overflow seat #{location} is already booked. Reseat that patron.")
  end
end

# Staff set a booked seat's wheelchair state from the order page: nil (not in
# use), 'transfer' or 'wheelchair' (remains in the chair). Only remain puts
# the block in use; the block's overflow seats follow in the same transaction.
RSpec.describe SeatAssignment, '#set_wheelchair!' do
  include OverflowHoldFixtures

  before { allow(Resque).to receive(:enqueue) }

  let(:performance) { block_performance }
  let(:seats) { block_seats(performance) }

  def audit_comments(order)
    Audited::Audit.where(auditable_type: order.class.base_class.name, auditable_id: order.id)
                  .where.not(comment: nil).pluck(:comment)
  end

  it 'sets remain, holds the block overflow seat and returns it as held' do
    seated_order(performance, seats[:w1a])

    result = seats[:w1a].reload.set_wheelchair!(SeatAssignment::WHEELCHAIR)

    expect(seats[:w1a].reload.accessibility).to eq(SeatAssignment::WHEELCHAIR)
    expect(status_of(seats[:o1])).to eq(SeatAssignment::BROKEN)
    expect(result.held.map(&:id)).to eq([seats[:o1].id])
    expect(result.conflicts).to be_empty
  end

  it 'clears the flag, puts the overflow seat back on sale and returns it as released' do
    seated_order(performance, seats[:w1a], wheelchair: [seats[:w1a]])
    OverflowHold.sync(performance.id)
    expect(status_of(seats[:o1])).to eq(SeatAssignment::BROKEN)

    result = seats[:w1a].reload.set_wheelchair!(nil)

    expect(seats[:w1a].reload.accessibility).to be_nil
    expect(status_of(seats[:o1])).to eq(SeatAssignment::AVAILABLE)
    expect(result.released.map(&:id)).to eq([seats[:o1].id])
    expect(result.held).to be_empty
  end

  it 'works on a removable seat' do
    seated_order(performance, seats[:r1])

    result = seats[:r1].reload.set_wheelchair!(SeatAssignment::WHEELCHAIR)

    expect(seats[:r1].reload).to be_wheelchair
    expect(result.held.map(&:id)).to eq([seats[:o1].id])
  end

  it 'writes an audit row on the order for each change, naming the new state' do
    order = seated_order(performance, seats[:w1a])
    location = seats[:w1a].seat.location

    seats[:w1a].reload.set_wheelchair!(SeatAssignment::WHEELCHAIR)
    seats[:w1a].reload.set_wheelchair!(SeatAssignment::TRANSFER)
    seats[:w1a].reload.set_wheelchair!(nil)

    expect(audit_comments(order)).to include("Wheelchair for #{location} set to: remains in wheelchair",
                                             "Wheelchair for #{location} set to: transfers to seat",
                                             "Wheelchair for #{location} set to: not in use")
  end

  it 'refuses a plain seat and changes nothing' do
    order = seated_order(performance, seats[:p1])
    comments_before = audit_comments(order)

    expect { seats[:p1].reload.set_wheelchair!(SeatAssignment::WHEELCHAIR) }
      .to raise_error(SeatAssignment::WheelchairChangeRefused,
                      "Seat #{seats[:p1].seat.location} is not a wheelchair space.")
    expect(seats[:p1].reload.accessibility).to be_nil
    expect(audit_comments(order)).to eq(comments_before)
    expect(seats.values.map { |sa| status_of(sa) }).not_to include(SeatAssignment::BROKEN)
  end

  it 'refuses an accessible seat that is only in a cart (Held)' do
    book!(seats[:w1a], status: SeatAssignment::TEMPORARY, wheelchair: false)

    expect { seats[:w1a].reload.set_wheelchair!(SeatAssignment::WHEELCHAIR) }
      .to raise_error(SeatAssignment::WheelchairChangeRefused,
                      "Seat #{seats[:w1a].seat.location} is not booked on a completed order.")
    expect(seats[:w1a].reload.accessibility).to be_nil
    expect(status_of(seats[:o1])).to eq(SeatAssignment::AVAILABLE)
  end

  it 'refuses an Available accessible seat' do
    expect { seats[:w1b].reload.set_wheelchair!(SeatAssignment::WHEELCHAIR) }
      .to raise_error(SeatAssignment::WheelchairChangeRefused, /is not booked on a completed order/)
    expect(seats[:w1b].reload.accessibility).to be_nil
    expect(status_of(seats[:o1])).to eq(SeatAssignment::AVAILABLE)
  end

  it 'holds the nearest seat instead of an overflow seat booked on another order and keeps the flag' do
    label_block!(seats)
    seated_order(performance, seats[:w1a])
    seated_order(performance, seats[:o1])

    result = seats[:w1a].reload.set_wheelchair!(SeatAssignment::WHEELCHAIR)

    expect(seats[:w1a].reload).to be_wheelchair
    expect(result.held.map(&:id)).to eq([seats[:r1].id])
    expect(result.conflicts).to be_empty
    expect(status_of(seats[:o1])).to eq(SeatAssignment::ASSIGNED)
    expect(status_of(seats[:r1])).to eq(SeatAssignment::BROKEN)
  end

  it 'reports an overflow seat booked on another order as a conflict and keeps the flag when the block is full' do
    seated_order(performance, seats[:w1a])
    seated_order(performance, seats[:o1], seats[:w1b], seats[:r1])

    result = seats[:w1a].reload.set_wheelchair!(SeatAssignment::WHEELCHAIR)

    expect(seats[:w1a].reload).to be_wheelchair
    expect(result.held).to be_empty
    expect(result.conflicts.map(&:id)).to eq([seats[:o1].id])
    expect(status_of(seats[:o1])).to eq(SeatAssignment::ASSIGNED)
  end

  it 'rolls the flag and the audit row back when the overflow recompute fails' do
    order = seated_order(performance, seats[:w1a])
    comments_before = audit_comments(order)
    allow(OverflowHold).to receive(:sync).and_raise(ActiveRecord::StatementInvalid, 'boom')

    expect { seats[:w1a].reload.set_wheelchair!(SeatAssignment::WHEELCHAIR) }
      .to raise_error(ActiveRecord::StatementInvalid)
    expect(seats[:w1a].reload.accessibility).to be_nil
    expect(audit_comments(order)).to eq(comments_before)
  end

  context 'with transfer' do
    it 'stores transfer, holds nothing and writes the audit comment' do
      order = seated_order(performance, seats[:w1a])

      result = seats[:w1a].reload.set_wheelchair!(SeatAssignment::TRANSFER)

      expect(seats[:w1a].reload).to have_attributes(accessibility: SeatAssignment::TRANSFER)
      expect(seats[:w1a]).to be_transfer
      expect(result.held).to be_empty
      expect(result.conflicts).to be_empty
      expect(seats.values.map { |sa| status_of(sa) }).not_to include(SeatAssignment::BROKEN)
      expect(audit_comments(order)).to include("Wheelchair for #{seats[:w1a].seat.location} set to: transfers to seat")
    end

    it 'releases the hold a previous remain had caused' do
      seated_order(performance, seats[:w1a], wheelchair: [seats[:w1a]])
      OverflowHold.sync(performance.id)
      expect(status_of(seats[:o1])).to eq(SeatAssignment::BROKEN)

      result = seats[:w1a].reload.set_wheelchair!(SeatAssignment::TRANSFER)

      expect(seats[:w1a].reload).to be_transfer
      expect(status_of(seats[:o1])).to eq(SeatAssignment::AVAILABLE)
      expect(result.released.map(&:id)).to eq([seats[:o1].id])
      expect(result.held).to be_empty
    end

    it 'can be set on an overflow seat' do
      seated_order(performance, seats[:o1])

      seats[:o1].reload.set_wheelchair!(SeatAssignment::TRANSFER)

      expect(seats[:o1].reload).to be_transfer
    end
  end

  it 'refuses an unknown value and changes nothing' do
    order = seated_order(performance, seats[:w1a], wheelchair: [seats[:w1a]])
    OverflowHold.sync(performance.id)
    comments_before = audit_comments(order)

    expect { seats[:w1a].reload.set_wheelchair!('carried') }
      .to raise_error(SeatAssignment::WheelchairChangeRefused,
                      "That is not a wheelchair setting for seat #{seats[:w1a].seat.location}.")
    expect(seats[:w1a].reload.accessibility).to eq(SeatAssignment::WHEELCHAIR)
    expect(status_of(seats[:o1])).to eq(SeatAssignment::BROKEN)
    expect(audit_comments(order)).to eq(comments_before)
  end

  it 'refuses a boolean (the old switch API) and changes nothing' do
    seated_order(performance, seats[:w1a])

    expect { seats[:w1a].reload.set_wheelchair!(true) }.to raise_error(SeatAssignment::WheelchairChangeRefused)
    expect(seats[:w1a].reload.accessibility).to be_nil
  end
end

# A patron who transfers from a wheelchair into the seat leaves the chair
# elsewhere: the seat is recorded, but it does not put its block in use.
RSpec.describe OverflowHold, 'with transfer seats' do
  include OverflowHoldFixtures

  before { allow(Resque).to receive(:enqueue) }

  let(:performance) { block_performance }
  let(:seats) { block_seats(performance) }

  it 'does not hold the overflow seat for an Assigned transfer seat' do
    seated_order(performance, seats[:w1a], transfer: [seats[:w1a]])

    result = described_class.sync(performance.id)

    expect(result).not_to be_changed
    expect(status_of(seats[:o1])).to eq(SeatAssignment::AVAILABLE)
    expect(seats.values.map { |sa| status_of(sa) }).not_to include(SeatAssignment::BROKEN)
  end

  it 'holds the overflow seat when the block has one remain and one transfer seat' do
    seated_order(performance, seats[:w1a], seats[:w1b], wheelchair: [seats[:w1a]], transfer: [seats[:w1b]])

    result = described_class.sync(performance.id)

    expect(result.held.map(&:id)).to eq([seats[:o1].id])
    expect(status_of(seats[:o1])).to eq(SeatAssignment::BROKEN)
  end

  it 'gives a transfer-only order no held seats and no conflicts' do
    seated_order(performance, seats[:o1])
    order = seated_order(performance, seats[:w1a], transfer: [seats[:w1a]])
    described_class.sync(performance.id)

    expect(described_class.held_for(order)).to be_empty
    expect(described_class.conflicts_for(order)).to be_empty
  end

  describe 'Change Seating' do
    def begin_reseat(order, from, to)
      from.reload.begin_release_from_order(order.uuid)
      expect(to.reload.assign_to_order(order.uuid, 999, 0, nil)).to be(true)
    end

    let!(:order) { seated_order(performance, seats[:w1a], transfer: [seats[:w1a]]) }

    it 'carries transfer to a new accessible seat and holds nothing' do
      begin_reseat(order, seats[:w1a], seats[:w2])

      expect(SeatAssignment.reseating_commit(order.uuid)).to eq('success')

      expect(seats[:w2].reload).to have_attributes(status: SeatAssignment::ASSIGNED,
                                                   accessibility: SeatAssignment::TRANSFER)
      expect(seats[:w1a].reload).to have_attributes(status: SeatAssignment::AVAILABLE, accessibility: nil)
      expect(status_of(seats[:o2])).to eq(SeatAssignment::AVAILABLE)
    end

    it 'carries transfer to an overflow seat' do
      begin_reseat(order, seats[:w1a], seats[:o2])

      expect(SeatAssignment.reseating_commit(order.uuid)).to eq('success')

      expect(seats[:o2].reload).to have_attributes(status: SeatAssignment::ASSIGNED,
                                                   accessibility: SeatAssignment::TRANSFER)
    end

    it 'drops transfer on a plain seat' do
      begin_reseat(order, seats[:w1a], seats[:p1])

      expect(SeatAssignment.reseating_commit(order.uuid)).to eq('success')

      expect(seats[:p1].reload).to have_attributes(status: SeatAssignment::ASSIGNED, accessibility: nil)
    end
  end
end

# Case 4 of the rule: the wheelchair is in the overflow seat itself, so another
# seat of the block (a substitute) is held instead. Block W1 is labelled
# A-06 (w1a), A-07 (w1b), A-08 (r1), A-09 (o1); A-08 is the overflow seat's
# nearest neighbour.
RSpec.describe OverflowHold, 'with the wheelchair in the overflow seat' do
  include OverflowHoldFixtures

  before do
    allow(Resque).to receive(:enqueue)
    label_block!(seats)
  end

  let(:performance) { block_performance }
  let(:seats) { block_seats(performance) }

  def broken_ids
    SeatAssignment.where(performance_id: performance.id, status: SeatAssignment::BROKEN).pluck(:id)
  end

  def in_overflow_seat
    seated_order(performance, seats[:o1], wheelchair: [seats[:o1]])
  end

  it 'holds the neighbour when a wheelchair order completes in the overflow seat' do
    cart = bare_order(performance)
    book!(seats[:o1], status: SeatAssignment::TEMPORARY, order: cart)

    result = SeatAssignment.assign_seats_to_saved_order(cart.uuid)

    expect(status_of(seats[:o1])).to eq(SeatAssignment::ASSIGNED)
    expect(status_of(seats[:r1])).to eq(SeatAssignment::BROKEN)
    expect(result.held.map(&:id)).to eq([seats[:r1].id])
    expect(broken_ids).to eq([seats[:r1].id])
  end

  it 'puts the neighbour back on sale when SeatRelease frees the order (refund)' do
    order = in_overflow_seat
    described_class.sync(performance.id)
    expect(status_of(seats[:r1])).to eq(SeatAssignment::BROKEN)

    SeatRelease.new(order).apply!

    expect(status_of(seats[:o1])).to eq(SeatAssignment::AVAILABLE)
    expect(status_of(seats[:r1])).to eq(SeatAssignment::AVAILABLE)
    expect(broken_ids).to be_empty
  end

  it 'is idempotent' do
    in_overflow_seat
    described_class.sync(performance.id)

    result = described_class.sync(performance.id)

    expect(result).not_to be_changed
    expect(broken_ids).to eq([seats[:r1].id])
  end

  it 'does not move the substitute when a nearer seat is later freed' do
    neighbour = seated_order(performance, seats[:r1])
    in_overflow_seat
    described_class.sync(performance.id)
    expect(broken_ids).to eq([seats[:w1b].id])

    SeatRelease.new(neighbour).apply!
    result = described_class.sync(performance.id)

    expect(result).not_to be_changed
    expect(status_of(seats[:r1])).to eq(SeatAssignment::AVAILABLE)
    expect(broken_ids).to eq([seats[:w1b].id])
  end

  it 'holds one seat with a second wheelchair in the block, and the overflow seat once the first leaves' do
    first = in_overflow_seat
    described_class.sync(performance.id)
    seated_order(performance, seats[:w1a], wheelchair: [seats[:w1a]])
    described_class.sync(performance.id)
    expect(broken_ids).to eq([seats[:r1].id])

    SeatRelease.new(first).apply!

    expect(status_of(seats[:w1a])).to eq(SeatAssignment::ASSIGNED)
    expect(broken_ids).to eq([seats[:o1].id])
    expect(status_of(seats[:r1])).to eq(SeatAssignment::AVAILABLE)
  end

  {
    'not in use' => nil,
    'transfer' => SeatAssignment::TRANSFER
  }.each do |label, value|
    it "releases the substitute when the overflow seat's booking is set to #{label}" do
      in_overflow_seat
      described_class.sync(performance.id)

      result = seats[:o1].reload.set_wheelchair!(value)

      expect(result.released.map(&:id)).to eq([seats[:r1].id])
      expect(result.held).to be_empty
      expect(broken_ids).to be_empty
    end
  end

  it 'holds the overflow seat and releases the substitute when Change Seating moves the wheelchair to A-06' do
    order = in_overflow_seat
    described_class.sync(performance.id)
    seats[:o1].reload.begin_release_from_order(order.uuid)
    expect(seats[:w1a].reload.assign_to_order(order.uuid, 999, 0, nil)).to be(true)

    expect(SeatAssignment.reseating_commit(order.uuid)).to eq('success')

    expect(seats[:w1a].reload).to have_attributes(status: SeatAssignment::ASSIGNED,
                                                  accessibility: SeatAssignment::WHEELCHAIR)
    expect(broken_ids).to eq([seats[:o1].id])
  end

  describe '.held_for, .conflicts_for and .conflict_line' do
    it 'returns the substitute as held for the order' do
      order = in_overflow_seat
      described_class.sync(performance.id)

      expect(described_class.held_for(order).map(&:id)).to eq([seats[:r1].id])
      expect(described_class.conflicts_for(order)).to be_empty
    end

    it 'returns the nearest patron seat as the conflict when no seat is free, worded as a seat' do
      other = seated_order(performance, seats[:w1a], seats[:w1b], seats[:r1])
      order = in_overflow_seat
      result = described_class.sync(performance.id)

      expect(result.conflicts.map(&:id)).to eq([seats[:r1].id])
      expect(described_class.held_for(order)).to be_empty
      expect(described_class.conflicts_for(order).map(&:id)).to eq([seats[:r1].id])
      expect(described_class.conflict_line(seats[:r1].reload))
        .to eq("Seat A-08 is already booked on order ##{other.id}. Reseat that patron.")
    end
  end

  describe 'seat counts' do
    before { in_overflow_seat }

    it 'counts the substitute as house-held' do
      described_class.sync(performance.id)

      expect(performance.house_held_seats).to eq(1)
    end

    it 'takes the substitute off the seats left' do
      left = performance.number_of_seats_left

      described_class.sync(performance.id)

      expect(performance.number_of_seats_left).to eq(left - 1)
    end
  end
end

# Case 3 of the rule: a patron without the wheelchair flag has the overflow
# seat, so the patron keeps it and another seat of the block (a substitute)
# is held instead. Block W1 is labelled A-06 (w1a), A-07 (w1b), A-08 (r1),
# A-09 (o1); A-08 is the overflow seat's nearest neighbour.
RSpec.describe OverflowHold, 'with a patron in the overflow seat' do
  include OverflowHoldFixtures

  before do
    allow(Resque).to receive(:enqueue)
    label_block!(seats)
  end

  let(:performance) { block_performance }
  let(:seats) { block_seats(performance) }

  def broken_ids
    SeatAssignment.where(performance_id: performance.id, status: SeatAssignment::BROKEN).pluck(:id)
  end

  def wheelchair_order
    seated_order(performance, seats[:w1a], wheelchair: [seats[:w1a]])
  end

  it 'holds the neighbour when one order has a wheelchair seat and the overflow seat without one' do
    order = seated_order(performance, seats[:w1b], seats[:o1], wheelchair: [seats[:w1b]])

    result = described_class.sync(performance.id)

    expect(result.held.map(&:id)).to eq([seats[:r1].id])
    expect(result.conflicts).to be_empty
    expect(status_of(seats[:o1])).to eq(SeatAssignment::ASSIGNED)
    expect(described_class.held_for(order).map(&:id)).to eq([seats[:r1].id])
    expect(described_class.conflicts_for(order)).to be_empty
  end

  it 'holds a substitute when a transfer patron has the overflow seat' do
    seated_order(performance, seats[:o1], transfer: [seats[:o1]])
    wheelchair_order

    result = described_class.sync(performance.id)

    expect(result.held.map(&:id)).to eq([seats[:r1].id])
    expect(result.conflicts).to be_empty
    expect(seats[:o1].reload).to have_attributes(status: SeatAssignment::ASSIGNED,
                                                 accessibility: SeatAssignment::TRANSFER)
  end

  it 'holds a substitute while the overflow seat is in a cart, and moves the hold back when the cart lets it go' do
    uuid = SecureRandom.uuid
    book!(seats[:o1], status: SeatAssignment::TEMPORARY, wheelchair: false, uuid: uuid)
    wheelchair_order
    described_class.sync(performance.id)
    expect(broken_ids).to eq([seats[:r1].id])

    seats[:o1].reload.unassign_from_order(uuid)

    expect(seats[:o1].reload).to have_attributes(status: SeatAssignment::BROKEN, order_uuid: nil)
    expect(status_of(seats[:r1])).to eq(SeatAssignment::AVAILABLE)
    expect(broken_ids).to eq([seats[:o1].id])
  end

  it 'moves the hold back to the overflow seat when its cart expires' do
    book!(seats[:o1], status: SeatAssignment::TEMPORARY, wheelchair: false)
    wheelchair_order
    described_class.sync(performance.id)
    expect(broken_ids).to eq([seats[:r1].id])
    seats[:o1].update_columns(updated_at: 1.day.ago)

    SeatAssignment.release_expired_temporary_holds

    expect(broken_ids).to eq([seats[:o1].id])
    expect(status_of(seats[:r1])).to eq(SeatAssignment::AVAILABLE)
  end

  it 'reports the overflow seat as the conflict and holds nothing when the block has no free seat' do
    other = seated_order(performance, seats[:o1], seats[:w1b], seats[:r1])
    order = wheelchair_order

    result = described_class.sync(performance.id)

    expect(result).not_to be_changed
    expect(result.conflicts.map(&:id)).to eq([seats[:o1].id])
    expect(broken_ids).to be_empty
    expect(described_class.conflicts_for(order).map(&:id)).to eq([seats[:o1].id])
    expect(described_class.conflict_line(seats[:o1].reload))
      .to eq("Overflow seat A-09 is already booked on order ##{other.id}. Reseat that patron.")
  end

  it 'puts the substitute back on sale when the wheelchair order is refunded' do
    seated_order(performance, seats[:o1])
    order = wheelchair_order
    described_class.sync(performance.id)
    expect(broken_ids).to eq([seats[:r1].id])

    SeatRelease.new(order).apply!

    expect(status_of(seats[:w1a])).to eq(SeatAssignment::AVAILABLE)
    expect(status_of(seats[:o1])).to eq(SeatAssignment::ASSIGNED)
    expect(broken_ids).to be_empty
  end

  it 'does not move the substitute on a second sync' do
    seated_order(performance, seats[:o1])
    wheelchair_order
    described_class.sync(performance.id)

    result = described_class.sync(performance.id)

    expect(result).not_to be_changed
    expect(result.conflicts).to be_empty
    expect(broken_ids).to eq([seats[:r1].id])
  end

  it 'does not move the substitute when a nearer seat is later freed' do
    neighbour = seated_order(performance, seats[:r1])
    seated_order(performance, seats[:o1])
    wheelchair_order
    described_class.sync(performance.id)
    expect(broken_ids).to eq([seats[:w1b].id])

    SeatRelease.new(neighbour).apply!

    expect(status_of(seats[:r1])).to eq(SeatAssignment::AVAILABLE)
    expect(broken_ids).to eq([seats[:w1b].id])
  end
end
