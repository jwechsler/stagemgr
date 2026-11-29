# Automatic holds in wheelchair blocks (plan-seat-features.md, decisions
# 3-5 and the 2026-11-27 decisions).
#
# Seats sharing a block code on a seat map form a block. Any featured seat
# (wheelchair, removable or overflow) can be booked with a wheelchair. For
# one performance, a block is IN USE while one of its featured seats is
# booked with a wheelchair on a saved order (status Assigned, or Releasing
# mid Change Seating, see IN_USE_STATUSES; never a cart). "With a
# wheelchair" means the patron remains in it (SeatAssignment#wheelchair?);
# a patron who transfers into the seat (SeatAssignment#transfer?) holds
# nothing and counts as any other patron's seat below. In a block in use,
# each overflow seat gives up exactly one seat, held by the house as N/A
# (SeatAssignment::BROKEN): nobody can buy it.
#
# 1. overflow seat Available: it is held;
# 2. overflow seat already N/A: it stays held;
# 3. overflow seat a patron has without the wheelchair flag (Assigned, Held
#    in a cart or Releasing): the patron keeps it and another seat of the
#    block is held instead (a SUBSTITUTE, chosen as in case 4). With no
#    seat to substitute, the overflow seat is a CONFLICT: the wheelchair
#    booking still stands, the seat is left alone and reported, and the box
#    office reseats that patron (NotificationMailer#wheelchair_conversion_alert
#    names it). When that patron's cart is released, the overflow seat is
#    Available again, so it is held itself and the substitute goes back on sale;
# 4. the wheelchair is in the overflow seat itself: a SUBSTITUTE is held. A
#    seat of the block already N/A and not otherwise accounted for comes
#    first, so a substitute stays put; otherwise the Available seat nearest
#    the overflow seat in label order (a tie goes to the lower label). With
#    no Available seat left, the nearest seat a patron has without a
#    wheelchair is the conflict; if every other seat is a wheelchair booking
#    there is nothing to report.
#
# An overflow seat in a cart with the wheelchair flag gives up nothing until
# its order completes (then case 4).
#
# No seat is counted twice: with several overflow seats in a block, each
# gives up its own seat. So "N slots, one fewer with a wheelchair" holds
# wherever the wheelchair sits. Example, block W1 = A-06, A-07 wheelchair,
# A-08 removable, A-09 overflow: a wheelchair booked at A-06 holds A-09; a
# wheelchair booked at A-09 holds A-08, its neighbour; so does a wheelchair
# booked at A-06 while another patron has A-09.
#
# Every N/A seat the rule does not call for goes back to Available: in a
# block no longer in use, a substitute no longer needed, a seat whose
# feature an editor save changed. N/A means nothing else today.
#
# This is a recompute of the whole performance, not per-event bookkeeping:
# every path that changes a seat's status or wheelchair flag calls sync, and
# whatever happened before, the result is the state the rule asks for. That
# keeps it idempotent and means no path can leave a stale hold behind. The
# rule for one block is OverflowHoldBlockPlan.
#
# Concurrency: sync locks the assignment row of every seat in a block (and
# every N/A row) in id order before reading statuses, so the substitute is
# chosen from the latest committed state; it serializes with any other
# sync, with SeatAssignmentsController#reserve (which locks the one seat it
# assigns and refuses a seat that is not Available) and with any writer
# still holding a row it changed. It joins the caller's transaction when
# there is one.
class OverflowHold
  Result = Struct.new(:held, :released, :conflicts, keyword_init: true) do
    def self.empty
      new(held: [], released: [], conflicts: [])
    end

    def changed?
      held.any? || released.any?
    end

    def merge(other)
      Result.new(held: held + other.held, released: released + other.released,
                 conflicts: conflicts + other.conflicts)
    end
  end

  # A featured seat in one of these statuses, with its wheelchair flag set,
  # puts its block in use. Releasing is the old seat of a Change Seating still
  # in progress: it is on a completed order until the reseat commits (and a
  # rollback makes it Assigned again), so the hold stays meanwhile instead of
  # putting the held seat on sale for the length of the reseat.
  IN_USE_STATUSES = [SeatAssignment::ASSIGNED, SeatAssignment::RELEASING].freeze

  # A seat a patron has: never taken from them. Another seat of the block is
  # held instead, or, with none free, the seat is reported.
  PATRON_STATUSES = [SeatAssignment::ASSIGNED, SeatAssignment::TEMPORARY, SeatAssignment::RELEASING].freeze

  # performance_ids: one id or an enumerable of ids; nils are ignored.
  # Returns one Result for all of them.
  def self.sync(performance_ids)
    Array(performance_ids).compact.uniq.reduce(Result.empty) do |result, performance_id|
      result.merge(new(performance_id).sync)
    end
  end

  # The seats in the blocks of +order+'s wheelchair bookings that a patron
  # has (an order or a cart) and the rule says must be given up: the seats
  # the box office must reseat.
  def self.conflicts_for(order)
    in_order_blocks(order).group_by { |sa| sa.seat.block_code }.values
                          .flat_map { |seats| OverflowHoldBlockPlan.new(seats).plan.conflicts }
                          .sort_by { |sa| [sa.seat.location.to_s, sa.id] }
  end

  # The seats in the blocks of +order+'s wheelchair bookings that are held
  # automatically right now, overflow seats and substitutes alike.
  def self.held_for(order)
    in_order_blocks(order).select(&:house_held?)
  end

  # Staff-facing wording for one conflict, shared by the wheelchair alert
  # email and the order page's wheelchair switch. Held means the seat is only
  # being picked (in a cart, or on an order being edited); otherwise booked.
  def self.conflict_line(assignment)
    seat = "#{seat_noun(assignment)} #{assignment.seat.location}"
    order_id = assignment.order&.id
    if assignment.temporary?
      return "#{seat} is in another patron's cart. Reseat that patron if they buy it." unless order_id

      "#{seat} is being picked on order ##{order_id}. Reseat that patron if they keep it."
    elsif order_id
      "#{seat} is already booked on order ##{order_id}. Reseat that patron."
    else
      "#{seat} is already booked. Reseat that patron."
    end
  end

  # "Overflow seat" for an overflow seat, "Seat" for a substitute.
  def self.seat_noun(assignment)
    assignment.seat.overflow? ? 'Overflow seat' : 'Seat'
  end

  def self.in_order_blocks(order)
    blocks = wheelchair_blocks(order)
    return [] if blocks.empty?

    SeatAssignment.joins(:seat).includes(:seat, :order)
                  .where(performance_id: order.performance_id, seats: { block_code: blocks })
                  .sort_by { |sa| [sa.seat.location.to_s, sa.id] }
  end

  def self.wheelchair_blocks(order)
    return [] if order.uuid.blank? || order.performance_id.nil?

    SeatAssignment.joins(:seat)
                  .where(order_uuid: order.uuid, performance_id: order.performance_id, status: IN_USE_STATUSES)
                  .where(accessibility: SeatAssignment::WHEELCHAIR)
                  .where(seats: { feature: Seat::FEATURES })
                  .where.not(seats: { block_code: nil })
                  .distinct.pluck('seats.block_code')
  end
  private_class_method :seat_noun, :in_order_blocks, :wheelchair_blocks

  def initialize(performance_id)
    @performance_id = performance_id
  end

  def sync
    return Result.empty unless overflow_or_held?

    result = SeatAssignment.transaction { recompute(locked_rows) }
    queue_house_count_refresh if result.changed?
    result
  end

  private

  # One cheap unlocked read: the performance's block seats and anything
  # already N/A. Most performances (no overflow seat, nothing held) stop here.
  def candidates
    @candidates ||= SeatAssignment.joins(:seat).where(performance_id: @performance_id)
                                  .where('seats.block_code IS NOT NULL OR seat_assignments.status = ?',
                                         SeatAssignment::BROKEN)
                                  .pluck('seat_assignments.id', 'seats.feature', 'seat_assignments.status')
  end

  def overflow_or_held?
    candidates.any? { |_id, feature, status| feature == Seat::OVERFLOW || status == SeatAssignment::BROKEN }
  end

  # Locked in id order, so two syncs (or a sync and another writer locking
  # rows in the same order) wait for each other instead of interleaving.
  def locked_rows
    SeatAssignment.where(id: candidates.map(&:first)).order(:id).lock.includes(:seat).to_a
  end

  def recompute(rows)
    to_hold, conflicts = plan(rows)

    Result.new(
      held: write(to_hold.select { |sa| sa.status == SeatAssignment::AVAILABLE },
                  from: SeatAssignment::AVAILABLE, to: SeatAssignment::BROKEN),
      released: write(rows.select(&:house_held?) - to_hold,
                      from: SeatAssignment::BROKEN, to: SeatAssignment::AVAILABLE),
      conflicts: conflicts
    )
  end

  # [seats to hold, conflicts] across every block of the performance.
  def plan(rows)
    plans = rows.select { |sa| sa.seat.block_code.present? }
                .group_by { |sa| sa.seat.block_code }.values
                .map { |seats| OverflowHoldBlockPlan.new(seats).plan }
    [plans.flat_map(&:to_hold), plans.flat_map(&:conflicts)]
  end

  # The status condition repeats what the locked read saw, so the write can
  # never turn a seat someone else just took into N/A (or the reverse).
  def write(assignments, from:, to:)
    return [] if assignments.empty?

    SeatAssignment.where(id: assignments.map(&:id), status: from).update_all(status: to, updated_at: Time.current)
    assignments.each do |sa|
      sa.status = to
      sa.clear_attribute_changes([:status])
    end
  end

  # As TicketOrder#queue_house_count_refresh. Rails 6.1 has no after-commit
  # hook outside a model, so when sync runs inside a caller's transaction
  # (order save, seat release) this enqueues before that commits. Accepted:
  # the job only reads, every caller's transaction is short and commits
  # straight after, and the order paths (completion, refund, cancel) queue
  # the same refresh again from TicketOrder's after_commit. At worst the
  # cached house count lags until the next refresh or sweep.
  def queue_house_count_refresh
    Resque.enqueue(CalculateHouseCountsJob, @performance_id)
  end
end
