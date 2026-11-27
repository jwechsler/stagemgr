# Automatic holds on overflow seats (plan-seat-features.md, decisions 3-5).
#
# Seats sharing a block code on a seat map form a block. For one
# performance, a block is IN USE while one of its wheelchair or removable
# seats is booked with a wheelchair on a saved order (status Assigned, or
# Releasing mid Change Seating, see IN_USE_STATUSES; never a cart). Then:
#
# - every overflow seat in the block that is Available becomes N/A
#   (SeatAssignment::BROKEN, "held by the house"): nobody can buy it;
# - an overflow seat a patron already has (Assigned, Held in a cart or
#   Releasing) is a CONFLICT: the wheelchair booking still stands, the seat
#   is left alone and reported, and the box office reseats that patron
#   (NotificationMailer#wheelchair_conversion_alert names it).
#
# A block not in use gives its N/A overflow seats back (Available). So does
# any N/A seat that is no longer an overflow seat in a block, e.g. after an
# editor save changed its feature: N/A means nothing else today.
#
# This is a recompute of the whole performance, not per-event bookkeeping:
# every path that changes a seat's status or wheelchair flag calls sync, and
# whatever happened before, the result is the state the rule asks for. That
# keeps it idempotent and means no path can leave a stale hold behind.
#
# Concurrency: sync locks every block seat's assignment row (wheelchair,
# removable and overflow alike) in id order before reading statuses, so it
# reads the latest committed state and serializes with any other sync, with
# SeatAssignmentsController#reserve (which locks the one seat it assigns and
# refuses a seat that is not Available) and with any writer still holding a
# row it changed. It joins the caller's transaction when there is one.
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

  # A wheelchair seat in one of these statuses, with its wheelchair flag set,
  # puts its block in use. Releasing is the old seat of a Change Seating still
  # in progress: it is on a completed order until the reseat commits (and a
  # rollback makes it Assigned again), so the hold stays meanwhile instead of
  # putting the overflow seat on sale for the length of the reseat.
  IN_USE_STATUSES = [SeatAssignment::ASSIGNED, SeatAssignment::RELEASING].freeze

  # An overflow seat a patron has: never taken from them, reported instead.
  PATRON_STATUSES = [SeatAssignment::ASSIGNED, SeatAssignment::TEMPORARY, SeatAssignment::RELEASING].freeze

  # performance_ids: one id or an enumerable of ids; nils are ignored.
  # Returns one Result for all of them.
  def self.sync(performance_ids)
    Array(performance_ids).compact.uniq.reduce(Result.empty) do |result, performance_id|
      result.merge(new(performance_id).sync)
    end
  end

  # The overflow seats in the blocks of +order+'s wheelchair seats that a
  # patron has (an order or a cart): the seats the box office must reseat.
  def self.conflicts_for(order)
    overflow_in_order_blocks(order).select { |sa| PATRON_STATUSES.include?(sa.status) }
  end

  # The overflow seats in the blocks of +order+'s wheelchair seats that are
  # held automatically right now.
  def self.held_for(order)
    overflow_in_order_blocks(order).select(&:house_held?)
  end

  # Staff-facing wording for one conflict, shared by the wheelchair alert
  # email and the order page's wheelchair switch. Held means the seat is only
  # being picked (in a cart, or on an order being edited); otherwise booked.
  def self.conflict_line(assignment)
    location = assignment.seat.location
    order_id = assignment.order&.id
    if assignment.temporary?
      return "Overflow seat #{location} is in another patron's cart. Reseat that patron if they buy it." unless order_id

      "Overflow seat #{location} is being picked on order ##{order_id}. Reseat that patron if they keep it."
    elsif order_id
      "Overflow seat #{location} is already booked on order ##{order_id}. Reseat that patron."
    else
      "Overflow seat #{location} is already booked. Reseat that patron."
    end
  end

  def self.overflow_in_order_blocks(order)
    blocks = wheelchair_blocks(order)
    return [] if blocks.empty?

    SeatAssignment.joins(:seat).includes(:seat, :order)
                  .where(performance_id: order.performance_id,
                         seats: { feature: Seat::OVERFLOW, block_code: blocks })
                  .sort_by { |sa| [sa.seat.location.to_s, sa.id] }
  end

  def self.wheelchair_blocks(order)
    return [] if order.uuid.blank? || order.performance_id.nil?

    SeatAssignment.joins(:seat)
                  .where(order_uuid: order.uuid, performance_id: order.performance_id, status: IN_USE_STATUSES)
                  .where.not(accessibility: nil)
                  .where(seats: { feature: Seat::WHEELCHAIR_FEATURES })
                  .where.not(seats: { block_code: nil })
                  .distinct.pluck('seats.block_code')
  end
  private_class_method :overflow_in_order_blocks, :wheelchair_blocks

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
                                  .where('(seats.block_code IS NOT NULL AND seats.feature IS NOT NULL) ' \
                                         'OR seat_assignments.status = ?', SeatAssignment::BROKEN)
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
    blocks = blocks_in_use(rows)
    overflow = rows.select { |sa| sa.seat.overflow? && sa.seat.block_code.present? }
    in_use_overflow = overflow.select { |sa| blocks.include?(sa.seat.block_code) }

    Result.new(
      held: write(in_use_overflow.select { |sa| sa.status == SeatAssignment::AVAILABLE },
                  from: SeatAssignment::AVAILABLE, to: SeatAssignment::BROKEN),
      released: write(rows.select(&:house_held?) - in_use_overflow,
                      from: SeatAssignment::BROKEN, to: SeatAssignment::AVAILABLE),
      conflicts: in_use_overflow.select { |sa| PATRON_STATUSES.include?(sa.status) }
    )
  end

  def blocks_in_use(rows)
    rows.select { |sa| sa.seat.accessible? && sa.wheelchair? && IN_USE_STATUSES.include?(sa.status) }
        .map { |sa| sa.seat.block_code }.compact.to_set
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
