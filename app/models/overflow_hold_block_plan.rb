# The hold rule for one block of one performance (see the header of
# overflow_hold.rb): which of its seats must be held by the house and which
# seats a patron has that the box office must reseat. Reads only; the
# caller writes. +seats+ are the block's seat assignments, seat loaded.
class OverflowHoldBlockPlan
  attr_reader :to_hold, :conflicts

  # A featured seat booked on a saved order (or Releasing mid Change
  # Seating) for a patron who remains in their wheelchair: this puts its
  # block in use. A transferring patron (SeatAssignment#transfer?) does not,
  # and is a patron seat like any other (a conflict, never claimed for free).
  def self.wheelchair_booking?(assignment)
    assignment.seat.accessible? && assignment.wheelchair? && OverflowHold::IN_USE_STATUSES.include?(assignment.status)
  end

  def initialize(seats)
    @seats = seats.sort_by { |sa| [sa.seat.location.to_s, sa.id] }
    @claimed = Set.new
    @to_hold = []
    @conflicts = []
  end

  def in_use?
    @seats.any? { |sa| self.class.wheelchair_booking?(sa) }
  end

  # Each overflow seat gives up one seat. Overflow seats that can account
  # for themselves go first, so a substitute is never one of them.
  def plan
    return self unless in_use?

    with_wheelchair, without_wheelchair = overflow_seats.partition { |sa| self.class.wheelchair_booking?(sa) }
    without_wheelchair.each { |sa| settle_itself(sa) }
    with_wheelchair.each { |sa| settle_with_substitute(sa) }
    self
  end

  private

  def overflow_seats
    @seats.select { |sa| sa.seat.overflow? }
  end

  # Cases 1-3: the overflow seat is held, stays held, or is a conflict.
  # An overflow seat in a cart with the wheelchair flag gives up nothing
  # yet: its order completing makes it case 4, and until then holds wait
  # as for any cart.
  def settle_itself(assignment)
    if [SeatAssignment::AVAILABLE, SeatAssignment::BROKEN].include?(assignment.status)
      hold(assignment)
    elsif OverflowHold::PATRON_STATUSES.include?(assignment.status) && !assignment.wheelchair?
      conflict(assignment)
    else
      claim(assignment)
    end
  end

  # Case 4: another seat of the block is given up instead. A seat already
  # held comes first, so an existing substitute stays put and a recompute
  # never moves the hold; then the nearest Available seat; failing both,
  # the nearest seat a patron has without a wheelchair is reported.
  def settle_with_substitute(overflow)
    substitute = nearest(overflow, &:house_held?) ||
                 nearest(overflow) { |sa| sa.status == SeatAssignment::AVAILABLE }
    return hold(substitute) if substitute

    patron = nearest(overflow) { |sa| OverflowHold::PATRON_STATUSES.include?(sa.status) && !sa.wheelchair? }
    conflict(patron) if patron
  end

  # Nearest other unclaimed seat the block accepts, by position in label order;
  # a tie goes to the lower label.
  def nearest(origin)
    origin_index = @seats.index(origin)
    @seats.each_with_index
          .select { |sa, _index| @claimed.exclude?(sa.id) && sa.id != origin.id && yield(sa) }
          .min_by { |_sa, index| [(index - origin_index).abs, index] }
          &.first
  end

  def hold(assignment)
    @to_hold << assignment
    claim(assignment)
  end

  def conflict(assignment)
    @conflicts << assignment
    claim(assignment)
  end

  def claim(assignment)
    @claimed << assignment.id
  end
end
