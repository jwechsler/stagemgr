class SeatAssignment < ApplicationRecord
  before_destroy :verify_unused

  belongs_to :order, foreign_key: :order_uuid, primary_key: :uuid, optional: true, inverse_of: :seats
  belongs_to :seat, inverse_of: :seat_assignments
  belongs_to :performance, inverse_of: :seat_assignments
  belongs_to :ticket_class, optional: true
  has_one :ticket_line_item, inverse_of: :seat_assignment

  # BROKEN ("N/A") means held by the house: today only a seat a wheelchair
  # block gives up while it is in use (OverflowHold sets and clears it). The
  # constant keeps its old name because other code reads it.
  SEAT_STATUSES = (
  AVAILABLE, ASSIGNED, TEMPORARY, RELEASING, BROKEN =
    "Available", "Assigned", "Held", "Releasing", "N/A")

  # Values of `accessibility`, set only on a featured seat (Seat#accessible?);
  # nil means no wheelchair. WHEELCHAIR: the patron remains in their
  # wheelchair, which puts the seat's block in use (OverflowHold). TRANSFER:
  # the patron uses a wheelchair but moves into the seat; recorded, shown to
  # staff and in the box-office alert, but it holds nothing.
  WHEELCHAIR = 'wheelchair'.freeze
  TRANSFER = 'transfer'.freeze
  ACCESSIBILITY_VALUES = [WHEELCHAIR, TRANSFER].freeze

  # Staff wording for each state, as in the order history and the order page.
  ACCESSIBILITY_DESCRIPTIONS = {
    WHEELCHAIR => 'remains in wheelchair', TRANSFER => 'transfers to seat', nil => 'not in use'
  }.freeze

  # Raised by #set_wheelchair! for a seat whose wheelchair flag staff may not
  # change; the message is safe to show them.
  class WheelchairChangeRefused < StandardError; end

  # The patron remains in their wheelchair: the only state that holds seats.
  def wheelchair?
    accessibility == WHEELCHAIR
  end

  # The patron uses a wheelchair but transfers into the seat.
  def transfer?
    accessibility == TRANSFER
  end

  # Either of the above: the box office should know about this seat.
  def wheelchair_user?
    wheelchair? || transfer?
  end

  # An ACCESSIBILITY_VALUES entry, or nil for anything else (blank, unknown).
  def self.accessibility_value(value)
    ACCESSIBILITY_VALUES.include?(value) ? value : nil
  end

  # Held by the house (N/A): not for sale, on no order. See OverflowHold.
  def house_held?
    status == BROKEN
  end

  # NOTE: this "available" is a PER-SEAT reserved-seating concept and is unrelated
  # to Performance#seats_available / HouseCount#available_seats (which are aggregate
  # seat counts) or to Order::ON_HOLD_STATUSES. Here a seat is available when it is
  # unassigned (AVAILABLE) -- or, when a specific order's UUID is supplied, when it
  # is already assigned to that same order (so a buyer can keep their own seats).
  def available?(check_order_uuid = nil)
    a = status.eql?(AVAILABLE)
    a ||= assigned?(check_order_uuid) unless check_order_uuid.nil?
    a
  end

  def assigned?(check_order_uuid = nil)
    use_uuid = check_order_uuid || order_uuid
    !use_uuid.nil? && [TEMPORARY, ASSIGNED, RELEASING].include?(status) && order_uuid.eql?(check_order_uuid)
  end

  def temporary?
    status.eql?(TEMPORARY)
  end

  def releasing?(check_order_uuid)
    status.eql?(RELEASING) && assigned?(check_order_uuid)
  end

  def self.available_seat_assignments(performance, order = nil)
    if performance.seat_assignments.empty? and performance.production.has_reserved_seating? then
      performance.seat_assignments << performance.production.seat_map.create_inventory_for_performance(performance)
    end
    performance.seat_assignments
  end

  def self.seating_as_list(order_uuid, assignment_types)
    SeatAssignment.includes(:seat).where("status in (:assignment_types) and order_uuid = :order_uuid",
                                         order_uuid: order_uuid,
                                         assignment_types: assignment_types).all.map { |sa| sa.seat.location }.sort.join(", ")
  end

  # Proxy for seat location
  #
  def location; end

  def assign_to_order(order_uuid, limit_seats = 999, ticket_class_id = nil, accessibility = nil)
    number_assigned = SeatAssignment.where(status: [SeatAssignment::TEMPORARY, SeatAssignment::ASSIGNED],
                                           order_uuid: order_uuid).size
    unless number_assigned >= limit_seats
      # House-held (BROKEN, "N/A") seats have a null order_uuid but must never be claimed into a cart.
      claimable = "id = :id and (order_uuid is null or order_uuid = '' or order_uuid = :order_uuid) and status <> :house_held"
      SeatAssignment.where(claimable, id: id, order_uuid: order_uuid, house_held: SeatAssignment::BROKEN).update_all(
        order_uuid: order_uuid, ticket_class_id: ticket_class_id, updated_at: Time.now, status: SeatAssignment::TEMPORARY, accessibility: accessibility
      )
      reload
    end
    (self.order_uuid == order_uuid)
  end

  def begin_release_from_order(order_uuid)
    self.status = RELEASING
    save!
  end

  # Zoned pricing: before a reseat is finalized, every ticket class being
  # released must be placeable on a distinct newly-held seat whose zone it
  # matches. Specific-zone classes can only take seats in their own zone;
  # wildcard ("*") classes take anything, so feasibility reduces to a per-zone
  # count check. Returns nil when feasible, or a human-readable conflict.
  def self.reseating_zone_conflict(order_uuid)
    # Same per-seat class SeatReseat pairs with: the linked line item's, else the seat's.
    release_classes = SeatReseat.new(order_uuid).release_classes
    return nil if release_classes.empty?

    incoming_zone_counts = where(order_uuid: order_uuid, status: TEMPORARY)
                           .includes(:seat).map { |sa| sa.seat.zone }.tally

    specific = release_classes.compact
                              .reject { |tc| tc.zone_id == ZoneMatchable::WILDCARD }
    specific.group_by(&:zone_id).each do |zone, classes|
      next if classes.size <= (incoming_zone_counts[zone] || 0)

      return "Not enough seats selected in zone #{zone} for " \
             "#{classes.map(&:class_name).uniq.join(', ')}"
    end
    nil
  end

  def self.reseating_commit(order_uuid)
    o = Order.find_by(uuid: order_uuid)
    return 'Unable to find the order for these seats' if o.nil?

    # Compare against seat-holding tickets only — number_of_tickets would also
    # count non-seat (holds_seats=false) tickets and make mixed orders
    # impossible to reseat.
    if SeatAssignment.current_seat_assignments(o.uuid).count.eql?(o.number_of_seats)
      conflict = reseating_zone_conflict(order_uuid)
      return conflict unless conflict.nil?

      SeatAssignment.transaction do
        # Move line items, class, price and order id onto the new seats first.
        unmatched = SeatReseat.new(order_uuid).apply!
        if unmatched
          conflict = unmatched
          raise ActiveRecord::Rollback
        end

        performance_ids = reseating_performance_ids(order_uuid)
        SeatAssignment.where(order_uuid: order_uuid, status: SeatAssignment::TEMPORARY).update_all(
          status: SeatAssignment::ASSIGNED, updated_at: Time.now
        )
        # A released seat keeps nothing of the order: a stale order_id or class
        # would otherwise survive into its next sale.
        SeatAssignment.where(order_uuid: order_uuid, status: SeatAssignment::RELEASING).update_all(
          status: SeatAssignment::AVAILABLE, order_uuid: nil, order_id: nil, ticket_class_id: nil,
          price_override: nil, accessibility: nil, updated_at: Time.now
        )
        OverflowHold.sync(performance_ids)
      end
      conflict || "success"
    else
      Rails.logger.debug("Mismatched seats for order #{o.id}")
      "failure"
    end
  end

  def self.reseating_rollback(order_uuid)
    SeatAssignment.transaction do
      performance_ids = reseating_performance_ids(order_uuid)
      SeatAssignment.where(order_uuid: order_uuid, status: SeatAssignment::RELEASING).update_all(
        status: SeatAssignment::ASSIGNED, updated_at: Time.now
      )
      SeatAssignment.where(order_uuid: order_uuid, status: SeatAssignment::TEMPORARY).update_all(
        status: SeatAssignment::AVAILABLE, order_uuid: nil, updated_at: Time.now, accessibility: nil
      )
      OverflowHold.sync(performance_ids)
    end
  end

  # Performances of the seats a Change Seating is moving between, read before
  # the status flips (the scopes above select on status).
  def self.reseating_performance_ids(order_uuid)
    where(order_uuid: order_uuid, status: [TEMPORARY, RELEASING]).distinct.pluck(:performance_id)
  end

  # Order completion (Processed or Hold): the cart's seats become the order's.
  # This is what puts an overflow seat on hold (OverflowHold).
  def self.assign_seats_to_saved_order(order_uuid)
    order = Order.find_by(uuid: order_uuid)
    return if order.nil?

    seats = SeatAssignment.where(order_uuid: order_uuid, status: SeatAssignment::TEMPORARY)
    performance_ids = seats.distinct.pluck(:performance_id)
    seats.update_all(status: ASSIGNED, updated_at: Time.now, order_id: order.id)
    OverflowHold.sync(performance_ids)
  end

  # Expired TEMPORARY holds are released when no order owns them yet, or when
  # the owning order is already settled. A settled order holds TEMPORARY seats
  # only mid-way through Add to Order or Change Seating; an abandoned pick
  # there would otherwise sit forever, then be swept into the order by the next
  # save (TicketOrder#finalize_seat_assignments) with no line item behind it.
  # A settled order's hold that already has a line item is left alone: it is
  # paid for (legacy side-door edits), and freeing it would let it be resold.
  def self.release_expired_temporary_holds
    results = SeatAssignment.where(
      "updated_at < :expire_time and status = :temp_status and " \
      "(order_uuid is null or not exists (select * from orders where uuid=order_uuid) " \
      "or (exists (select * from orders where uuid = order_uuid and status in (:settled_statuses)) " \
      "and not exists (select * from line_items where line_items.seat_assignment_id = seat_assignments.id)))",
      expire_time: Time.now - Rails.configuration.x.server_config['order_expiration_in_minutes'].to_i.minutes,
      temp_status: SeatAssignment::TEMPORARY,
      settled_statuses: Order::SETTLED_STATUSES
    )
    count = release_seat_assignments(results)
    Rails.logger.info("Released #{count} expired seat assignments") unless count.zero?
    count
  end

  def self.release_temporary_holds_for_performance(performance_id)
    # Find TEMPORARY seats for this performance that either:
    # - Have no order_uuid, OR
    # - The order no longer exists, OR
    # - The order is not in a holding status
    results = SeatAssignment.where(
      "performance_id = :performance_id and status = :temp_status and " \
      "(order_uuid is null or " \
      "not exists (select * from orders where uuid = seat_assignments.order_uuid and status in (:holding_statuses)))",
      performance_id: performance_id,
      temp_status: SeatAssignment::TEMPORARY,
      holding_statuses: Order::HOLDING_SEAT_STATUSES
    )
    count = release_seat_assignments(results)
    Rails.logger.info("Released #{count} temporary holds for performance #{performance_id}") unless count.zero?
    count
  end

  def unassign_from_order(ticket_order_uuid)
    if order_uuid.eql?(ticket_order_uuid)
      self.order_id = nil
      self.order_uuid = nil
      self.status = SeatAssignment::AVAILABLE
      self.accessibility = nil
      save
      OverflowHold.sync(performance_id)
    end
    order_uuid.nil? || (order_uuid != ticket_order_uuid)
  end

  # Staff set a booked seat's wheelchair state after the sale (admin order
  # page): nil (not in use), TRANSFER or WHEELCHAIR. Only a featured seat
  # (Seat#accessible?) on a saved order (Assigned) may change, and only to
  # one of those values; anything else raises WheelchairChangeRefused with a
  # message fit for staff. The change, an audit comment on the order and
  # the overflow recompute share one transaction. Returns the
  # OverflowHold::Result for the performance.
  def set_wheelchair!(value)
    transaction do
      lock!
      refuse_wheelchair_change!(value)
      update!(accessibility: value)
      record_wheelchair_change_on_order(value)
      OverflowHold.sync(performance_id)
    end
  end

  def self.current_seat_assignments(order_uuid, exclude_sa_id = nil)
    if exclude_sa_id.nil?
      SeatAssignment.where("status in (:assigned_statuses) and order_uuid = :uuid",
                           assigned_statuses: [SeatAssignment::ASSIGNED, SeatAssignment::TEMPORARY],
                           uuid: order_uuid)
    else
      SeatAssignment.where("status in (:assigned_statuses) and order_uuid = :uuid and id <> :sa_id",
                           assigned_statuses: [SeatAssignment::ASSIGNED, SeatAssignment::TEMPORARY],
                           uuid: order_uuid,
                           sa_id: exclude_sa_id)
    end
  end

  private

  def self.release_seat_assignments(seat_assignments)
    count = 0
    performance_ids = Set.new
    SeatAssignment.transaction do
      seat_assignments.each do |sa|
        sa.order_uuid = nil
        sa.accessibility = nil
        sa.status = SeatAssignment::AVAILABLE
        sa.save!
        performance_ids << sa.performance_id
        count += 1
      end
      # An overflow seat freed from a cart while its block is in use is held,
      # not put back on sale.
      OverflowHold.sync(performance_ids)
    end
    count
  end

  def refuse_wheelchair_change!(value)
    location = seat.location
    raise WheelchairChangeRefused, "Seat #{location} is not a wheelchair space." unless seat.accessible?
    unless value.nil? || ACCESSIBILITY_VALUES.include?(value)
      raise WheelchairChangeRefused, "That is not a wheelchair setting for seat #{location}."
    end
    return if status == ASSIGNED

    raise WheelchairChangeRefused, "Seat #{location} is not booked on a completed order."
  end

  # Order history row, as Add to Order writes one (TicketOrderAddition).
  def record_wheelchair_change_on_order(value)
    return if order.nil?

    order.audits.create!(action: 'update', audited_changes: {},
                         comment: "Wheelchair for #{seat.location} set to: #{ACCESSIBILITY_DESCRIPTIONS[value]}")
  end

  def verify_unused
    return if order_uuid.blank?

    errors.add(:base, 'Cannot delete a seat assignment that belongs to an order.')
    throw(:abort)
  end
end
