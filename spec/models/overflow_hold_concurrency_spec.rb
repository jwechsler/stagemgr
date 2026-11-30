require 'rails_helper'
require Rails.root.join('spec/support/overflow_hold_fixtures')

# OverflowHold under concurrent writers on block W1 (two wheelchair seats, a
# removable seat and overflow seat o1). Sync locks every block seat in id
# order, so whichever writer arrives first, the block gives up exactly one seat
# while it is in use: the overflow seat, or a substitute when a patron got the
# overflow seat first; never neither, never both.
#
# Rounds cycle through three arrivals: both threads released together by a
# barrier, then each thread in turn given a head start (a latch the leader
# opens once it holds its row locks), so both orders really happen.
#
# Each thread needs its own committed view of the data, so this runs outside
# the per-example transaction (:concurrent_db) and deletes what it created.
module OverflowHoldRace
  ROUNDS = 12
  ARRIVALS = [nil, 0, 1].freeze # nil: together; otherwise the index of the leading job
  THREAD_JOIN_TIMEOUT = 30
end

RSpec.describe OverflowHold, 'under concurrent orders', :concurrent_db do
  self.use_transactional_tests = false

  include ConcurrentDbSnapshot
  include OverflowHoldFixtures

  around { |example| with_db_snapshot { example.run } }

  let(:performance) { block_performance }
  let(:seats) { block_seats(performance) }
  let!(:deadlocks) { [] }

  before do
    allow(Resque).to receive(:enqueue)
    # The leading thread opens the latch once sync holds its row locks.
    allow_any_instance_of(described_class).to receive(:locked_rows).and_wrap_original do |original, *args|
      original.call(*args).tap { Thread.current[:race_latch]&.count_down }
    end
  end

  # Runs each job on its own thread and connection. Returns :ok, false (a
  # refused grab) or the error raised. A deadlock victim is retried once,
  # as the app would on a resubmitted request, and counted in +deadlocks+.
  def race(jobs, lead:)
    barrier = Concurrent::CyclicBarrier.new(jobs.size)
    latch = Concurrent::CountDownLatch.new(1)
    threads = jobs.each_with_index.map do |job, index|
      Thread.new do
        ActiveRecord::Base.connection_pool.with_connection do
          barrier.wait
          Thread.current[:race_latch] = latch if index == lead
          latch.wait(OverflowHoldRace::THREAD_JOIN_TIMEOUT) if lead && index != lead
          run_with_one_retry(job)
        rescue StandardError => e
          e
        ensure
          latch.count_down if index == lead
        end
      end
    end
    threads.map { |t| t.join(OverflowHoldRace::THREAD_JOIN_TIMEOUT) ? t.value : :timed_out }
  end

  def run_with_one_retry(job)
    job.call
  rescue ActiveRecord::Deadlocked => e
    deadlocks << e
    Thread.current[:race_latch] = nil
    job.call
  end

  # Every seat of the performance Available, then +bookings+ (role => [status, order]).
  def reset!(bookings)
    SeatAssignment.where(performance_id: performance.id)
                  .update_all(status: SeatAssignment::AVAILABLE, order_uuid: nil, order_id: nil,
                              accessibility: nil, ticket_class_id: nil)
    bookings.each { |role, (status, order)| book!(seats[role], status: status, order: order) }
    described_class.sync(performance.id)
  end

  def complete(order)
    lambda do
      SeatAssignment.assign_seats_to_saved_order(order.uuid)
      :ok
    end
  end

  # What SeatAssignmentsController#reserve does to the seat: lock its row,
  # check it is Available, put it in the cart. False when refused.
  def grab(assignment, cart)
    lambda do
      SeatAssignment.transaction do
        sa = SeatAssignment.find(assignment.id)
        sa.lock!
        Thread.current[:race_latch]&.count_down
        sa.available?(cart.uuid) && sa.assign_to_order(cart.uuid) && :ok
      end
    end
  end

  def release(order)
    lambda do
      SeatRelease.new(order).apply!
      :ok
    end
  end

  # Deadlocks are retried, not failed: say how many there were.
  def report_deadlocks
    return if deadlocks.empty?

    RSpec.configuration.reporter.message("#{RSpec.current_example.description}: #{deadlocks.size} deadlock(s) retried")
  end

  def each_round
    OverflowHoldRace::ROUNDS.times do |round|
      yield OverflowHoldRace::ARRIVALS[round % OverflowHoldRace::ARRIVALS.size], round
    end
  end

  it 'holds the overflow seat once when two wheelchair orders in the block complete together' do
    first = bare_order(performance)
    second = bare_order(performance)

    each_round do |lead, round|
      reset!(w1a: [SeatAssignment::TEMPORARY, first], w1b: [SeatAssignment::TEMPORARY, second])

      results = race([complete(first), complete(second)], lead: lead)

      expect(results).to eq(%i[ok ok]), "round #{round}: #{results.inspect}"
      expect(SeatAssignment.where(performance_id: performance.id, status: SeatAssignment::BROKEN).pluck(:id))
        .to eq([seats[:o1].id]), "round #{round}"
      expect([status_of(seats[:w1a]), status_of(seats[:w1b])]).to all(eq(SeatAssignment::ASSIGNED))
    end
    report_deadlocks
  end

  # Block W1 labelled A-06..A-09, so A-08 (r1) is the substitute.
  it 'either holds the overflow seat or leaves it to the patron who grabbed it and holds a substitute' do
    label_block!(seats)
    wheelchair = bare_order(performance)
    cart = bare_order(performance)
    outcomes = []

    each_round do |lead, round|
      reset!(w1a: [SeatAssignment::TEMPORARY, wheelchair])

      completed, grabbed = race([complete(wheelchair), grab(seats[:o1], cart)], lead: lead)

      expect(completed).to eq(:ok), "round #{round}: #{completed.inspect}"
      expect([:ok, false]).to include(grabbed), "round #{round}: #{grabbed.inspect}"
      expect(status_of(seats[:w1a])).to eq(SeatAssignment::ASSIGNED)
      overflow = seats[:o1].reload
      held = SeatAssignment.where(performance_id: performance.id, status: SeatAssignment::BROKEN).pluck(:id)
      if grabbed == :ok
        expect(overflow).to have_attributes(status: SeatAssignment::TEMPORARY, order_uuid: cart.uuid)
        expect(held).to eq([seats[:r1].id]), "round #{round}"
        expect(described_class.sync(performance.id).conflicts).to be_empty, "round #{round}"
      else
        expect(overflow).to have_attributes(status: SeatAssignment::BROKEN, order_uuid: nil), "round #{round}"
        expect(held).to eq([overflow.id]), "round #{round}"
      end
      outcomes << grabbed
    end
    expect(outcomes.uniq).to contain_exactly(:ok, false)
    report_deadlocks
  end

  # The wheelchair is in the overflow seat (A-09), so its nearest neighbour
  # A-08 (r1) is the would-be substitute; a patron grabs A-08 meanwhile.
  it 'gives up exactly one seat when the wheelchair completes in the overflow seat as a patron grabs the neighbour' do
    label_block!(seats)
    wheelchair = bare_order(performance)
    cart = bare_order(performance)
    outcomes = []

    each_round do |lead, round|
      reset!(o1: [SeatAssignment::TEMPORARY, wheelchair])

      completed, grabbed = race([complete(wheelchair), grab(seats[:r1], cart)], lead: lead)

      expect(completed).to eq(:ok), "round #{round}: #{completed.inspect}"
      expect([:ok, false]).to include(grabbed), "round #{round}: #{grabbed.inspect}"
      expect(status_of(seats[:o1])).to eq(SeatAssignment::ASSIGNED)
      held = SeatAssignment.where(performance_id: performance.id, status: SeatAssignment::BROKEN).pluck(:id)
      neighbour = seats[:r1].reload
      if grabbed == :ok
        expect(neighbour).to have_attributes(status: SeatAssignment::TEMPORARY, order_uuid: cart.uuid)
        expect(held).to eq([seats[:w1b].id]), "round #{round}"
      else
        expect(neighbour).to have_attributes(status: SeatAssignment::BROKEN, order_uuid: nil), "round #{round}"
        expect(held).to eq([seats[:r1].id]), "round #{round}"
      end
      outcomes << grabbed
    end
    expect(outcomes.uniq).to contain_exactly(:ok, false)
    report_deadlocks
  end

  it 'keeps the overflow seat held when one wheelchair order is released as another completes' do
    leaving = bare_order(performance, status: Order::PROCESSED)
    arriving = bare_order(performance)

    each_round do |lead, round|
      reset!(w1a: [SeatAssignment::ASSIGNED, leaving], w1b: [SeatAssignment::TEMPORARY, arriving])
      expect(status_of(seats[:o1])).to eq(SeatAssignment::BROKEN)

      results = race([release(leaving), complete(arriving)], lead: lead)

      expect(results).to eq(%i[ok ok]), "round #{round}: #{results.inspect}"
      expect(status_of(seats[:o1])).to eq(SeatAssignment::BROKEN), "round #{round}"
      expect(seats[:w1a].reload).to have_attributes(status: SeatAssignment::AVAILABLE, order_uuid: nil)
      expect(status_of(seats[:w1b])).to eq(SeatAssignment::ASSIGNED)
    end
    report_deadlocks
  end
end
