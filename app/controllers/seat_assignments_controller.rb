class SeatAssignmentsController < ApplicationController
  # Declared above protect_from_forgery, which empties the session of a request
  # it cannot verify: the check reads the session as it arrived.
  before_action :log_seat_request_token_check, unless: -> { request.get? || request.head? }
  protect_from_forgery with: :null_session
  helper SeatAssignmentHelper

  expose :performance, lambda {
    Performance.find(params[:performance_id])
  }

  expose :seat_assignments, lambda {
    sa = SeatAssignment.includes(:seat).joins(:seat).where(performance_id: performance.id).merge(Seat.order(:origin_y, :origin_x))
    if sa.empty? and !performance.production.seat_map.nil?
      sa = performance.production.seat_map.create_inventory_for_performance(performance)
    end
    sa
  }

  def index
    respond_to do |format|
      format.html do
        # Publicly routed: the staff markers follow the signed-in user's
        # ability (the one that unlocks backend ticket classes), never a param.
        render partial: 'available_seatmap',
               locals: { ticket_order_uuid: params[:ticket_order_uuid], performance: performance,
                         staff_view: can?(:view_backend_classes, TicketClassAllocation) }
      end
      format.json do
        render json: seat_assignments.map { |sa|
          { id: sa.id, seat_id: sa.seat_id, status: sa.status, label: sa.seat.location, origin_x: sa.seat.origin_x,
            origin_y: sa.seat.origin_y, width: sa.seat.width, accessible: sa.seat.accessible? }
        }
      end
    end
  end

  def reserve
    respond_to do |format|
      format.html do
        raise 'Action not allowed'
      end
      format.json do
        order_uuid = params[:order_uuid]
        ticket_class_id = params[:ticket_class_id]
        max_tickets = params[:max_tickets]
        price_override = parse_price_override(params[:price_override], ticket_class_id)
        unless order_uuid.nil?
          max_seatable = can?(:seat_unlimited, SeatAssignment) ? 9999 : 20
          sa = SeatAssignment.find(params[:id])
          # Only a featured seat (wheelchair, removable or overflow) can be
          # booked for a wheelchair user (remains in or transfers from their
          # chair); any other value or seat stores nothing.
          accessible_setting = SeatAssignment.accessibility_value(params[:accessible]) if sa.seat.accessible?

          # Zoned pricing: reject before any mutation so a mismatch leaves no
          # state behind (no held seat, no TLI, no price_override). There is
          # deliberately no override path for this rule.
          if ticket_class_id.present?
            tc = TicketClass.find_by(id: ticket_class_id)
            # Non-seat-holding classes are sold through the non-seat ticket
            # picker and never occupy a physical seat. Reject before any
            # mutation, mirroring the zone guard below.
            if tc && !tc.holds_seats?
              render json: { id: sa.id, status: 'error',
                             message: "Ticket type #{tc.class_name} does not reserve a seat and cannot be assigned to seat #{sa.seat.location}" },
                     status: :unprocessable_entity
              return
            end
            if tc && !tc.sellable_for_zone?(sa.seat.zone)
              render json: { id: sa.id, status: 'error',
                             message: "Ticket type #{tc.class_name} is not available for seat #{sa.seat.location} (zone #{sa.seat.zone})" },
                     status: :unprocessable_entity
              return
            end
            # Backend classes (not web_visible) may only be sold by users with
            # the ability — the public popup never offers them, but reject a
            # hand-crafted request too, before any mutation.
            if tc && !tc.web_visible? && !can?(:view_backend_classes, TicketClassAllocation)
              render json: { id: sa.id, status: 'error',
                             message: "Ticket type #{tc.class_name} is not available for online purchase" },
                     status: :unprocessable_entity
              return
            end
          else
            # A classless reserve is how the reseating flow holds a replacement
            # seat (the class stays with the line item). The replacement seat
            # must sit in a zone served by at least one class being released;
            # cross-zone moves require an exchange instead.
            releasing_classes = TicketClass.where(
              id: SeatAssignment.where(order_uuid: order_uuid, performance_id: sa.performance_id,
                                       status: SeatAssignment::RELEASING).select(:ticket_class_id)
            )
            if releasing_classes.any? && releasing_classes.none? { |rc| rc.sellable_for_zone?(sa.seat.zone) }
              render json: { id: sa.id, status: 'error',
                             message: "Seat #{sa.seat.location} (zone #{sa.seat.zone}) is not available for your ticket type" },
                     status: :unprocessable_entity
              return
            end
          end

          tli_id = nil
          unless !max_tickets.nil? && current_assignment_count(order_uuid, sa.id) >= max_tickets.to_i
            SeatAssignment.transaction do
              # Row lock (reloads sa): overlapping reserves for one seat (a
              # double click) serialize here, so the second sees the first's
              # hold and its line item instead of inserting a duplicate TLI.
              sa.lock!
              if sa.available?(order_uuid)
                # A classless reserve of a seat this order is releasing (Change
                # Seating, seat picked back) keeps the seat's class.
                hold_class_id = ticket_class_id.blank? && sa.releasing?(order_uuid) ? sa.ticket_class_id : ticket_class_id.to_i
                sa.assign_to_order(order_uuid, max_seatable, hold_class_id, accessible_setting)
                sa.update(price_override: price_override) if price_override
                # Classless (reseating) holds never touch line items.
                tli_id = upsert_ticket_line_item_for(sa, order_uuid, price_override) if ticket_class_id.present?
              end
            end
          end
          status = view_context.assignment_keys(sa, order_uuid)
          render json: { id: sa.id, status: status, order_uuid: own_order_uuid(sa, order_uuid),
                         ticket_class_id: sa.ticket_class_id,
                         price_override: sa.price_override,
                         seat_label: sa.seat&.location,
                         ticket_line_item_id: tli_id,
                         unavailable: unavailable_seating_report(order_uuid, sa.performance_id),
                         current_seat_assignments: SeatAssignment.seating_as_list(order_uuid, [SeatAssignment::TEMPORARY, SeatAssignment::ASSIGNED]),
                         ticket_count: current_assignment_count(order_uuid) }
        end
      end
    end
  end

  def release
    respond_to do |format|
      format.html do
        raise 'Action not allowed'
      end
      format.json do
        order_uuid = params[:order_uuid]
        sa = SeatAssignment.find(params[:id])
        reseating = params[:reseating]
        released_ticket_class_id = sa.ticket_class_id
        SeatAssignment.transaction do
          # Serialize with any overlapping reserve/release for this seat.
          sa.lock!
          if reseating.nil?
            if sa.assigned?(order_uuid) && releasable_outside_reseating?(sa, order_uuid)
              destroy_ticket_line_item_for(sa)
              sa.unassign_from_order(order_uuid)
              sa.update(price_override: nil)
            end
          elsif sa.assigned?(order_uuid)
            sa.begin_release_from_order(order_uuid)
          end
        end
        status = view_context.assignment_keys(sa, order_uuid)
        render json: { id: sa.id, status: status, order_uuid: own_order_uuid(sa, order_uuid),
                       current_seat_assignments: SeatAssignment.seating_as_list(order_uuid, [SeatAssignment::TEMPORARY, SeatAssignment::ASSIGNED]),
                       ticket_class_id: released_ticket_class_id, unavailable: unavailable_seating_report(order_uuid, sa.performance_id),
                       ticket_count: current_assignment_count(order_uuid) }
      end
    end
  end

  def update_price_override
    respond_to do |format|
      format.json do
        order_uuid = params[:order_uuid]
        sa = SeatAssignment.find(params[:id])
        price_override = parse_price_override(params[:price_override], sa.ticket_class_id)
        unless sa.assigned?(order_uuid)
          render json: { status: 'error', message: 'Seat is not assigned to this order' }, status: :unprocessable_entity
          return
        end
        unless sa.ticket_class&.ticket_type == TicketClass::DONATION
          render json: { status: 'error', message: 'Price override only allowed on donation ticket classes' },
                 status: :unprocessable_entity
          return
        end
        SeatAssignment.transaction do
          sa.update(price_override: price_override)
          tli = sa.ticket_line_item
          tli.update(price_override: price_override) if tli
        end
        render json: { id: sa.id, price_override: sa.price_override, ticket_class_id: sa.ticket_class_id }
      end
    end
  end

  def release_temporary
    respond_to do |format|
      format.html do
        raise 'Action not allowed'
      end
      format.json do
        order_uuid = params[:order_uuid]
        holds = SeatAssignment.where('order_uuid = :order_uuid and status = :temp_assignment and performance_id <> :performance_id',
                                     order_uuid: order_uuid, temp_assignment: SeatAssignment::TEMPORARY,
                                     performance_id: params['exclude_performance_id'].to_i)
        performance_ids = holds.distinct.pluck(:performance_id)
        holds.update_all(order_uuid: nil, updated_at: Time.current, status: SeatAssignment::AVAILABLE)
        # A freed overflow seat in a block in use is held, not put back on sale.
        OverflowHold.sync(performance_ids)
        render json: { status: 'released' }
      end
    end
  end

  def commit_reseating
    respond_to do |format|
      format.html do
        raise 'Action not allowed'
      end
      format.json do
        order_uuid = params[:order_uuid]
        result = SeatAssignment.reseating_commit(order_uuid)
        success = result.eql?('success')
        render json: { status: success ? 'success' : 'failure',
                       message: success ? nil : result,
                       current_seat_assignments: SeatAssignment.seating_as_list(order_uuid,
                                                                                [SeatAssignment::TEMPORARY,
                                                                                 SeatAssignment::ASSIGNED]) }
      end
    end
  end

  def rollback_reseating
    respond_to do |format|
      format.html do
        raise 'Action not allowed'
      end
      format.json do
        order_uuid = params[:order_uuid]
        SeatAssignment.reseating_rollback(order_uuid)
        render json: { status: 'success' }
      end
    end
  end

  def unavailable_seating_report(order_uuid, performance_id)
    SeatAssignment.where(
      'performance_id = :performance_id and order_uuid <> :order_uuid and status not in(:available_status)',
      performance_id: performance_id,
      order_uuid: order_uuid,
      available_status: SeatAssignment::AVAILABLE
    ).all.map do |sa|
      sa.id
    end
  end

  protected

  def current_assignment_count(order_uuid, exclude_sa_id = nil)
    SeatAssignment.current_seat_assignments(order_uuid, exclude_sa_id).count
  end

  private

  # One log line for a seat request whose authenticity token or cart token is
  # not in order. The request then proceeds as usual.
  def log_seat_request_token_check
    authenticity = authenticity_token_status
    cart = CartToken.status(params[:cart_token], params[:order_uuid])
    return if authenticity == :ok && cart == :valid

    Rails.logger.info("[seat-requests] seat request token check: action=#{action_name} " \
                      "authenticity=#{authenticity} cart=#{cart} signed_in=#{signed_in_session?}")
  end

  def authenticity_token_status
    return :ok if verified_request?

    request_authenticity_tokens.all?(&:blank?) ? :missing : :invalid
  rescue ActionController::InvalidAuthenticityToken
    # Raised for an "Origin: null" header; verify_authenticity_token raises it again.
    :invalid
  end

  # Whether the session names a signed-in user. Read directly instead of through
  # current_user, which would be remembered past protect_from_forgery and would
  # save the user's last_request_at.
  def signed_in_session?
    user_id = session[ExceptionUserContext::SESSION_USER_ID_KEY]
    return false if user_id.blank?

    user = User.find_by(id: user_id)
    user.present? && user.logged_in? &&
      user.persistence_token == session[ExceptionUserContext::SESSION_TOKEN_KEY].to_s
  end

  # The seat's order uuid, only when it is the caller's own: whoever knows a
  # uuid can act on the seats held under it.
  def own_order_uuid(sa, order_uuid)
    sa.order_uuid if sa.order_uuid == order_uuid
  end

  # Returns a BigDecimal price override, or nil when the caller didn't send one
  # or the referenced ticket class isn't a Donation class.
  def parse_price_override(raw, ticket_class_id)
    return nil if raw.nil? || raw.to_s.strip.empty?

    tc = TicketClass.find_by(id: ticket_class_id)
    return nil unless tc&.ticket_type == TicketClass::DONATION

    value = BigDecimal(raw.to_s)
    value.positive? ? value : nil
  rescue ArgumentError
    nil
  end

  # When an Order record already exists for the seat's order_uuid (admin editing
  # a saved reserved-seat order), create or update the 1:1 TicketLineItem to
  # match the SeatAssignment. For new-order checkout the Order does not yet
  # exist, so we skip — the per-seat TLI is built from nested form attributes
  # when the order is submitted.
  #
  # A settled order is also skipped: a priced line item on a paid order must
  # come with a payment, so Add to Order (TicketOrderAddition) is the
  # only way to append one. Here the seat is just held TEMPORARY under the
  # order's uuid; the addition turns that hold into a line item when it is paid.
  def upsert_ticket_line_item_for(sa, order_uuid, price_override)
    return if sa.ticket_class_id.to_i.zero?

    order = Order.find_by(uuid: order_uuid)
    return unless order.is_a?(TicketOrder) && order.persisted?
    return if order.settled?

    tli = order.ticket_line_items.find_by(seat_assignment_id: sa.id) ||
          order.ticket_line_items.build(seat_assignment_id: sa.id)
    tli.ticket_class_id = sa.ticket_class_id
    tli.ticket_count = 1
    tli.price_override = price_override
    tli.save!
    tli.id
  end

  # Outside the reseating flow, a settled order may only drop seats it is
  # holding TEMPORARY (an Add to Order pick being undone). Its ASSIGNED seats
  # are paid for; releasing one here would delete its line item with no
  # refund. Change Seating (the reseating branch) and Exchange cover that.
  def releasable_outside_reseating?(sa, order_uuid)
    order = Order.find_by(uuid: order_uuid)
    return true unless order&.settled?

    sa.temporary?
  end

  def destroy_ticket_line_item_for(sa)
    tli = sa.ticket_line_item
    tli&.destroy
  end
end
