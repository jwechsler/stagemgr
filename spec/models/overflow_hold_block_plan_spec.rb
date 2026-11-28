require 'rails_helper'

# The hold rule for one block (header of overflow_hold.rb): in a block in use,
# each overflow seat gives up exactly one seat. Built from unsaved records with
# explicit ids; the plan only reads.
RSpec.describe OverflowHoldBlockPlan do
  def wc = [SeatAssignment::ASSIGNED, SeatAssignment::WHEELCHAIR]
  def patron = [SeatAssignment::ASSIGNED, nil]
  def transfer_seat = [SeatAssignment::ASSIGNED, SeatAssignment::TRANSFER]
  def cart = [SeatAssignment::TEMPORARY, nil]
  def na = [SeatAssignment::BROKEN, nil]

  # Block W1 as in OverflowHoldFixtures, labelled in layout order.
  def w1
    { 'A-06' => Seat::WHEELCHAIR, 'A-07' => Seat::WHEELCHAIR, 'A-08' => Seat::REMOVABLE, 'A-09' => Seat::OVERFLOW }
  end

  # A block with two overflow seats.
  def two_overflow = w1.merge('A-10' => Seat::OVERFLOW)

  # label => [status, accessibility]; seats not named are Available.
  def block_of(layout, states)
    layout.each_with_index.map do |(label, feature), index|
      status, accessibility = states.fetch(label, [SeatAssignment::AVAILABLE, nil])
      seat = Seat.new(location: label, row: 'A', seat_number: label[2..].to_i, feature: feature, block_code: 'W1')
      SeatAssignment.new(id: index + 1, seat: seat, status: status, accessibility: accessibility)
    end
  end

  def plan(states = {})
    plan_of(w1, states)
  end

  def plan_of(layout, states)
    described_class.new(block_of(layout, states).shuffle).plan
  end

  def labels(assignments)
    assignments.map { |sa| sa.seat.location }
  end

  describe 'with the wheelchair in a wheelchair seat' do
    it 'holds an Available overflow seat (case 1)' do
      result = plan('A-06' => wc)

      expect(labels(result.to_hold)).to eq(['A-09'])
      expect(result.conflicts).to be_empty
    end

    it 'keeps an overflow seat that is already N/A (case 2)' do
      result = plan('A-06' => wc, 'A-09' => na)

      expect(labels(result.to_hold)).to eq(['A-09'])
      expect(result.conflicts).to be_empty
    end

    it 'holds the nearest Available seat when a patron has the overflow seat without a wheelchair (case 3)' do
      result = plan('A-06' => wc, 'A-09' => patron)

      expect(labels(result.to_hold)).to eq(['A-08'])
      expect(result.conflicts).to be_empty
    end

    it 'holds a substitute when the overflow seat is in a cart without the wheelchair flag (case 3)' do
      result = plan('A-08' => wc, 'A-09' => cart)

      expect(labels(result.to_hold)).to eq(['A-07'])
      expect(result.conflicts).to be_empty
    end

    it 'holds a substitute when the overflow seat is Releasing without the wheelchair flag (case 3)' do
      result = plan('A-06' => wc, 'A-09' => [SeatAssignment::RELEASING, nil])

      expect(labels(result.to_hold)).to eq(['A-08'])
      expect(result.conflicts).to be_empty
    end

    it 'holds a substitute when a transfer patron has the overflow seat (case 3)' do
      result = plan('A-06' => wc, 'A-09' => transfer_seat)

      expect(labels(result.to_hold)).to eq(['A-08'])
      expect(result.conflicts).to be_empty
    end

    it 'keeps a seat of the block already N/A as the substitute in case 3, so a recompute never moves it' do
      result = plan('A-07' => wc, 'A-09' => patron, 'A-06' => na)

      expect(labels(result.to_hold)).to eq(['A-06'])
      expect(result.conflicts).to be_empty
    end

    it 'reports the overflow seat itself as the conflict when the block has no free seat (case 3)' do
      result = plan('A-06' => wc, 'A-07' => patron, 'A-08' => patron, 'A-09' => patron)

      expect(result.to_hold).to be_empty
      expect(labels(result.conflicts)).to eq(['A-09'])
    end

    it 'reports an overflow seat in a cart as the conflict when the block has no free seat (case 3)' do
      result = plan('A-06' => wc, 'A-07' => wc, 'A-08' => patron, 'A-09' => cart)

      expect(result.to_hold).to be_empty
      expect(labels(result.conflicts)).to eq(['A-09'])
    end

    it 'gives up nothing for an overflow seat in a cart with the wheelchair flag' do
      result = plan('A-06' => wc, 'A-09' => [SeatAssignment::TEMPORARY, SeatAssignment::WHEELCHAIR])

      expect(result.to_hold + result.conflicts).to be_empty
    end

    # The product owner's case: E03, E04, E05 (wheelchair), E06 (overflow);
    # one order has E05 remaining in the wheelchair and E06 without one.
    it 'holds E04 when one order has E05 in a wheelchair and the overflow seat E06 without one' do
      layout = { 'E03' => nil, 'E04' => nil, 'E05' => Seat::WHEELCHAIR, 'E06' => Seat::OVERFLOW }

      result = plan_of(layout, { 'E05' => wc, 'E06' => patron })

      expect(labels(result.to_hold)).to eq(['E04'])
      expect(result.conflicts).to be_empty
    end

    it 'puts the block in use for a Releasing wheelchair seat' do
      expect(labels(plan('A-07' => [SeatAssignment::RELEASING, SeatAssignment::WHEELCHAIR]).to_hold)).to eq(['A-09'])
    end
  end

  describe 'with the wheelchair in the overflow seat (case 4)' do
    it 'holds the nearest Available seat in label order' do
      result = plan('A-09' => wc)

      expect(labels(result.to_hold)).to eq(['A-08'])
      expect(result.conflicts).to be_empty
    end

    it 'skips a taken neighbour and holds the next nearest Available seat' do
      expect(labels(plan('A-09' => wc, 'A-08' => patron).to_hold)).to eq(['A-07'])
    end

    it 'breaks a tie in distance toward the lower label' do
      layout = { 'A-06' => Seat::WHEELCHAIR, 'A-07' => Seat::WHEELCHAIR, 'A-08' => Seat::OVERFLOW,
                 'A-09' => Seat::REMOVABLE }

      expect(labels(plan_of(layout, { 'A-08' => wc }).to_hold)).to eq(['A-07'])
    end

    it 'keeps a substitute that is already N/A even when a nearer seat is Available' do
      result = plan('A-09' => wc, 'A-06' => na)

      expect(labels(result.to_hold)).to eq(['A-06'])
      expect(result.conflicts).to be_empty
    end

    it 'holds the substitute for a Releasing wheelchair in the overflow seat' do
      expect(labels(plan('A-09' => [SeatAssignment::RELEASING, SeatAssignment::WHEELCHAIR]).to_hold)).to eq(['A-08'])
    end

    it 'with no Available seat, reports the nearest patron seat without a wheelchair, never a wheelchair booking' do
      result = plan('A-09' => wc, 'A-08' => wc, 'A-07' => patron, 'A-06' => patron)

      expect(result.to_hold).to be_empty
      expect(labels(result.conflicts)).to eq(['A-07'])
    end

    it 'holds nothing and reports nothing when every other seat is a wheelchair booking' do
      result = plan('A-09' => wc, 'A-08' => wc, 'A-07' => wc, 'A-06' => wc)

      expect(result.to_hold).to be_empty
      expect(result.conflicts).to be_empty
    end
  end

  describe 'with two overflow seats' do
    it 'holds the Available overflow seat and a separate substitute for the one with the wheelchair' do
      result = plan_of(two_overflow, 'A-10' => wc)

      expect(labels(result.to_hold)).to contain_exactly('A-09', 'A-08')
      expect(result.conflicts).to be_empty
    end

    it 'gives each overflow seat with a wheelchair its own substitute' do
      result = plan_of(two_overflow, 'A-09' => wc, 'A-10' => wc)

      expect(labels(result.to_hold)).to contain_exactly('A-08', 'A-07')
    end

    it 'never counts a seat twice across holds and conflicts' do
      result = plan_of(two_overflow, 'A-10' => wc, 'A-09' => patron, 'A-07' => patron, 'A-06' => patron)
      all = result.to_hold + result.conflicts

      expect(all.map(&:id).uniq.size).to eq(all.size)
      expect(labels(result.to_hold)).to eq(['A-08'])
      expect(labels(result.conflicts)).to eq(['A-07'])
    end

    it 'gives a patron-held overflow seat and a wheelchair overflow seat a substitute each' do
      result = plan_of(two_overflow, 'A-10' => wc, 'A-09' => patron)

      expect(labels(result.to_hold)).to contain_exactly('A-08', 'A-07')
      expect(result.conflicts).to be_empty
    end
  end

  describe 'with a transfer seat' do
    it 'never puts the block in use' do
      result = plan('A-06' => transfer_seat, 'A-09' => transfer_seat)

      expect(result).not_to be_in_use
      expect(result.to_hold + result.conflicts).to be_empty
    end

    it 'is an ordinary patron seat that can be the conflict' do
      result = plan('A-09' => wc, 'A-08' => transfer_seat, 'A-07' => wc, 'A-06' => wc)

      expect(result.to_hold).to be_empty
      expect(labels(result.conflicts)).to eq(['A-08'])
    end
  end

  describe 'with the block not in use' do
    it 'holds nothing, even an overflow seat already N/A' do
      result = plan('A-09' => na, 'A-06' => patron)

      expect(result).not_to be_in_use
      expect(result.to_hold + result.conflicts).to be_empty
    end

    it 'holds nothing for a wheelchair seat only in a cart' do
      result = plan('A-06' => [SeatAssignment::TEMPORARY, SeatAssignment::WHEELCHAIR])

      expect(result.to_hold + result.conflicts).to be_empty
    end
  end
end
