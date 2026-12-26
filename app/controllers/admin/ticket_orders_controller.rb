class Admin::TicketOrdersController < Admin::OrdersController
  load_and_authorize_resource
  include Admin::TicketOrdersHelper

  PICKUP_FALLBACK_SENTENCE = 'No email address was entered, so the tickets will be picked up at the box office.'.freeze

  before_action :ensure_splittable, only: %i[split finalize_split]
  # An addition (merge_target_id) is created by the normal create action.
  before_action :authorize_addition, only: :create
  before_action :authorize_submitted_performance, only: %i[create update]

  expose :order_production_id, lambda {
    if !@ticket_order.nil? && !@ticket_order.performance.nil?
      @ticket_order.performance.production_id
    elsif !params[:new_production_id].nil?
      params[:new_production_id]
    elsif !params[:production_id].nil?
      params[:production_id]
    else
      ''
    end
  }

  expose :order_production, -> { readable_productions.find(order_production_id) }

  autocomplete :production, :production_code
  autocomplete :ticket_class, :ticket_class_code

  def autocomplete_production_production_code
    term = params[:term].to_s
    production = Production.accessible_by(current_ability).where('(production_code like :code_term or name like :name_term) and status in (:visible_status_list)',
                                                                 code_term: "#{term}%", name_term: "%#{term}%", visible_status_list: Production.on_sale_statuses)
    render json: production.map { |prod|
      { id: prod.id,
        label: "#{prod.production_code} - #{prod.name}",
        value: prod.production_code,
        has_reserved_seats: prod.has_reserved_seating?,
        production_status: prod.status }
    }
  end

  def autocomplete_performance_performance_code
    if params[:production_id].present?
      production = Production.accessible_by(current_ability).find(params[:production_id].to_i)
    end
    if params[:production_id].blank? || production.nil?
      render json: []
    else
      performances = sellable_performances_with_partial_code(production, params[:term].to_s).includes(production: :venue)
      # digital_default: the delivery choice delivery_choice.js preselects
      # when staff pick this performance (Performance#box_office_digital_default?).
      render json: performances.map { |performance|
        { id: performance.id, label: "#{performance.performance_code} [#{performance.performance_date.to_formatted_s(:show_date)} #{performance.performance_time.to_formatted_s(:hour_min)} (#{performance.number_of_seats_left} remaining)]",
          value: performance.performance_code,
          digital_default: performance.box_office_digital_default? }
      }
    end
  end

  def autocomplete_ticket_line_item_ticket_class_code
    performance = Performance.accessible_by(current_ability).find_by_performance_code(params[:performance_code])
    if performance.nil?
      render json: []
    else
      ticket_classes = performance.production.ticket_classes.search_by_code_and_performance_id(
        params[:term].to_s, performance.id
      )
      render json: ticket_classes.reject { |tc| tc.software_managed }.map { |ticket_class|
        { id: ticket_class.id,
          value: ticket_class.class_code,
          label: "#{ticket_class.class_code} [#{ticket_class} (#{ticket_class.number_left(performance)} Tickets Left)]",
          ticket_type: ticket_class.ticket_type,
          ticket_price: ticket_class.ticket_price }
      }
    end
  end

  def autocomplete_special_offer_special_offer_code
    performance = Performance.accessible_by(current_ability).find_by(id: params[:performance_id])
    if performance.nil?
      render json: []
    else
      special_offers = SpecialOffer.find_all_by_performance(performance, params[:term].to_s, true)
      render json: special_offers.map { |offer|
        { id: offer.id, value: offer.code, label: "#{offer.code}: #{offer}" }
      }
    end
  end

  def new_for_production
    @ticket_order = TicketOrder.new
    @ticket_order.address = Address.new
    @production = readable_productions.find(params[:new_production_id])
    @ticket_order.ticket_line_items.build
    @ticket_order.status = Order::NEW
    @ticket_order.create_default_service_fees(@production)
    respond_to do |format|
      format.html { render 'edit', layout: true }
    end
  end

  def show; end

  # Add to Order: the normal order page, for a new order that will merge into
  # this one once it is processed (TicketOrderAddition).
  def add_to
    unless TicketOrderAddition.addable?(@ticket_order)
      flash[:error] = "Order ##{@ticket_order.id} can't be added to."
      return redirect_to(admin_ticket_order_path(@ticket_order))
    end

    @ticket_order = TicketOrderAddition.build_for(@ticket_order)
    # One blank line for the first item, as new_for_production builds;
    # set_ticket_classes_for_line_items drops it if left unused.
    @ticket_order.ticket_line_items.build
    render 'edit'
  end

  def new
    render '/general/unavailable'
  end

  def edit
    respond_to do |format|
      format.html { render 'edit' }
    end
  end

  def convert_to_donation
    donation_order = @ticket_order.convert_to_donation!
    flash[:notice] = "Order ##{@ticket_order.id} converted to Donation ##{donation_order.id}."
    redirect_to admin_donation_order_path(donation_order)
  rescue StandardError => e
    Rails.logger.error("Convert to donation failed for TicketOrder ##{@ticket_order.id}: #{e.message}")
    Rails.logger.error(e.backtrace.join("\n"))
    flash[:error] = "Could not convert to donation: #{e.message}"
    redirect_to admin_ticket_order_path(@ticket_order)
  end

  def cancel_held_during_seating
    @ticket_order.errors.add(:base, 'You can only cancel unsettled orders') if @ticket_order.settled?
    unless @ticket_order.performance.production.season_seating?
      @ticket_order.errors.add(:base,
                               'You can only cancel held orders for shows in season seating status')
    end
    if @ticket_order.settled? || !@ticket_order.performance.production.season_seating?
      edit
    else
      cancel
    end
  end

  def resend_confirmation
    @ticket_order.resend_confirmation!
    flash[:notice] = 'Confirmation email resent'
    respond_to do |format|
      format.html { render 'show', layout: true }
    end
  end

  # The Tickets box's "Issue Digital Ticket" link: a pickup order becomes
  # digital (the model issues its token on save) and the confirmation goes
  # out again, carrying the ticket.
  def issue_digital_ticket
    if !@ticket_order.can_issue_digital_ticket?
      flash[:error] = 'This order cannot be issued as a digital ticket.'
    elsif @ticket_order.update(digital_ticket: true)
      @ticket_order.resend_confirmation!
      flash[:notice] = 'Digital ticket issued. Resent confirmation email.'
    else
      flash[:error] = @ticket_order.errors.full_messages.to_sentence
    end
    redirect_to admin_ticket_order_path(@ticket_order)
  end

  # The Tickets box's "Issue Paper Ticket" link: a digital order becomes box
  # office pickup. Nothing is emailed or printed; Fulfill Order prints.
  def issue_paper_ticket
    if @ticket_order.can_issue_paper_ticket?
      @ticket_order.switch_to_pickup!
      flash[:notice] = 'This order is now a box office pickup. The digital ticket code will no longer admit.'
    else
      flash[:error] = 'This order cannot be switched to box office pickup.'
    end
    redirect_to admin_ticket_order_path(@ticket_order)
  rescue ActiveRecord::RecordInvalid => e
    flash[:error] = e.record.errors.full_messages.to_sentence
    redirect_to admin_ticket_order_path(@ticket_order)
  end

  def reprint
    printer = TicketPrinters.for(@ticket_order)
    if printer.csv_list?
      # A CSV list venue never prints; say so rather than queue a job that
      # prints nothing.
      flash[:error] = "Nothing to reprint: this order's venue is set to #{printer.label}."
    elsif @ticket_order.fulfilled?
      batch_id = PrintingService.reprint_order(@ticket_order.id)
      flash[:notice] = "Ticket reprinted on #{printer.label} (batch: #{batch_id})"
    end
    respond_to do |format|
      format.html { render 'show', layout: true }
    end
  end

  def create
    @ticket_order.uuid = params[:uuid] if params[:uuid].present?
    submitted_code = params[:ticket_order][:performance_code]
    @ticket_order.performance = Performance.find_by(performance_code: submitted_code)
    # Box office entry only: digital without an email address falls back to
    # pickup (note_pickup_fallback tells staff) rather than failing.
    # An addition never offers the choice: it keeps its target's delivery.
    @fell_back_to_pickup = !@ticket_order.addition? && @ticket_order.digital_ticket_without_email?
    @ticket_order.digital_ticket = false if @fell_back_to_pickup

    if @ticket_order.performance.nil?
      Rails.logger.warn(
        '[admin/ticket_orders#create] performance lookup miss ' \
        "production_id=#{params[:production_id].inspect} " \
        "performance_code=#{submitted_code.inspect} " \
        "performance_id_param=#{params[:performance_id].inspect}"
      )
      flash.now[:error] =
        'Please select a performance from the dropdown before placing the order ' \
        "(no performance matched code #{submitted_code.inspect})."
      render 'edit' and return
    end

    @ticket_order.status = Order::NEW if @ticket_order.status.nil?
    time_cutoff = @ticket_order.performance.to_time_with_zone - (Rails.configuration.x.server_config['minutes_before_performance_close_to_third_party_sales'] || 0).minutes
    action = params[:submit_action] || params[:commit]
    if action.eql?(Order::HOLD) && !(can?(:hold, TicketOrder) || @ticket_order.payment_type.allow_theater_user_holds?)
      flash[:error] =
        "You don't have permissions to put this order on hold with a payment type of #{@ticket_order.payment_type.display_name}"
      render 'edit'
    elsif can?(:order_anytime, TicketOrder) || (Time.now < time_cutoff)
      create_or_update(@ticket_order, params[:submit_action])
    else
      flash[:error] =
        "Orders for this performance must be placed through the box office after #{time_cutoff.strftime('%H:%M%p')} on #{time_cutoff.strftime('%m/%d/%y')}"
      render 'edit'
    end
  end

  def update
    @ticket_order.update(ticket_order_params)
    if @ticket_order.held? && !(can?(:hold, TicketOrder) || @ticket_order.payment_type.allow_theater_user_holds?)
      flash[:error] =
        "You don't have permissions to put this order on hold with a payment type of #{@ticket_order.payment_type.display_name}"
      render 'edit'
    else
      # update_ticket_line_items(params[:ticket_order][:ticket_line_items_attributes].values) unless params[:ticket_order][:ticket_line_items_attributes].nil?
      # @ticket_order.payment_type = PaymentType.find(params[:ticket_order][:payment_type_id])
      create_or_update(@ticket_order, params[:submit_action])
    end
  end

  # def update_ticket_line_items(ticket_lines)
  #   ticket_lines.each {|tli|
  #     c_id = tli['id']
  #     @ticket_order.ticket_line_items.select{|mli| mli.id == c_id.to_i}.each {|mli|
  #       mli.ticket_class_id = tli['ticket_class_id'].to_i unless tli['ticket_class_id'].blank?
  #       mli.ticket_count = tli['ticket_count'].to_i unless tli['ticket_count'].blank?
  #     }
  #   }
  # end

  def set_ticket_classes_for_line_items(order)
    return if params[:ticket_order][:ticket_line_items_attributes].nil?

    params[:ticket_order][:ticket_line_items_attributes].each_value do |tlia|
      code = tlia[:ticket_class_code]
      found = order.ticket_line_items.select { |tli| tli.id == tlia[:id].to_i }
      found.each do |tli|
        use_class = order.performance.ticket_class_allocations.select do |tca|
          !tca.ticket_class.nil? && tca.ticket_class.class_code == code && tca.available?
        end
        tli.ticket_class = use_class.first.ticket_class unless use_class.empty?
      end
    end
    # destroy, not delete: a persisted row would otherwise be orphaned
    # (order_id NULL) while still holding its unique seat FK.
    order.ticket_line_items.select { |tli| tli.ticket_class.nil? }.each do |tli|
      order.ticket_line_items.destroy(tli)
    end
  end

  def sellable_performances_with_partial_code(production, search_term)
    where_clause = 'production_id = :production_id and LOWER(performance_code) LIKE :search_term and status in (:sellable_statuses)'
    cannot? :sell_past_performances, TicketOrder do
      where_clause >> ' and performance_date >= curdate()'
    end
    Performance.accessible_by(current_ability).where(where_clause,
                                                     production_id: production.id,
                                                     search_term: "%#{search_term.to_s.downcase}%",
                                                     sellable_statuses: Performance.sellable_statuses).order('performance_code ASC')
  end

  def update_notes
    @order = TicketOrder.find(params[:id])
    update_order_notes_from_params(@order, params)
    @order.special_request = params[:special_request] if params.key?(:special_request)

    if @order.save
      flash[:notice] = 'Note updated.'
    else
      flash[:error] = @order.errors.full_messages.to_sentence
    end
    redirect_to action: 'show', id: @order.id
  end

  # The Tickets box's "Wheelchair" switch for one of this order's seats
  # (SeatAssignment#set_wheelchair!): params[:accessibility] is blank (not in
  # use), 'transfer' or 'wheelchair'; any other value is refused by the
  # model. Conflicts are worded as in the wheelchair alert email
  # (OverflowHold.conflict_line).
  def set_wheelchair
    assignment = @ticket_order.seats.includes(:seat).find_by(id: params[:seat_assignment_id])
    if assignment.nil?
      flash[:error] = 'That seat is not on this order.'
    else
      apply_wheelchair_switch(assignment, params[:accessibility].presence)
    end
    redirect_to admin_ticket_order_path(@ticket_order)
  end

  def split
    @tickets = @ticket_order.flatten_ticket_line_items
    respond_to do |format|
      format.html { render 'split', layout: true }
    end
  end

  def finalize_split
    order1 = nil
    order2 = nil
    TicketOrder.transaction do
      split_instructions = params[:splits]
      seat_assignments = @ticket_order.performance.seat_assignments.select do |sa|
        sa.order_uuid.eql?(@ticket_order.uuid)
      end.map { |sa| sa }

      ticket_class_ids = params[:ticket_classes].map { |tci| tci.to_i }
      tlids = params[:tlis].map { |tli| tli.to_i }
      seat_ids = params[:seats].map { |seat_id| seat_id.to_i }
      @ticket_order.flatten_ticket_line_items
      new_tickets = []
      flattened_tickets = []
      split_instructions.size.times do |index|
        # Non-seat tickets in a reserved house submit seats[]=0 (no seat to
        # move), so only look a seat up for positive ids.
        if @ticket_order.performance.production.has_reserved_seating? && seat_ids[index].positive?
          seat_assignment = seat_assignments.select { |sa| sa.seat_id.eql?(seat_ids[index]) }.first
          seat_assignments.delete_at(seat_assignments.index(seat_assignment))
          # we've found the correct seat assignment.  Now we need to adjust the ticket class
          seat_assignment.ticket_class_id = ticket_class_ids[index]
          seat_assignment.save!
        else
          seat_assignment = nil
        end
        original_ticket_line_item = @ticket_order.ticket_line_items.select { |tli| tli.id.eql?(tlids[index]) }.first
        new_flattened_tli = TicketOrder.create_ticket_line_item_for_split(original_ticket_line_item,
                                                                          ticket_class_ids[index], seat_assignment)
        flattened_tickets << new_flattened_tli
        new_tickets << new_flattened_tli if split_instructions[index].eql?('Order 2')
      end
      order1, order2 = @ticket_order.split(new_tickets, flattened_tickets)
    end
    if order1.nil? || order2.nil?
      flash[:error] = @ticket_order.errors.map { |e| e.full_message.to_sentence }.join(',')
      redirect_to action: 'split'
    else
      flash[:notice] = "Order split into orders ##{order1.id} and ##{order2.id}"
      redirect_to action: 'show'
    end
  end

  protected

  def ensure_splittable
    return if @ticket_order.splittable?

    flash[:error] = 'This order cannot be split.'
    redirect_to action: 'show', id: @ticket_order.id
  end

  def create_or_update(order, commit_action = nil)
    if convert_button_label_to_state(commit_action).eql?(Order::PROCESSED) && order.performance.production.season_seating? && current_user.cannot?(
      :process_orders_in_season_seating, TicketOrder
    )
      flash[:error] = 'Orders for productions in Season Seating status cannot be placed'
      render 'edit'
    elsif order.addition? && !placing_order?(commit_action)
      # An addition is placed in one step (TicketOrderAddition runs it as one
      # transaction), so it is never saved half-way: no Assign Seats or Hold.
      flash.now[:error] = 'An addition is placed in one step: use Place Order.'
      render 'edit'
    else
      set_payment_accessors_from_params(order, params[:ticket_order])
      set_ticket_classes_for_line_items(order)
      order.send_merge_confirmation = params[:send_confirmation] != '0' if order.addition?
      super(order)
      # A failed addition leaves no order behind; free the seats it held.
      TicketOrderAddition.release_holds(order) if order.addition? && !order.addition_placed?
    end
  end

  def placing_order?(commit_action)
    label = params[:submit_action].presence || commit_action
    label.present? && convert_button_label_to_state(label).eql?(Order::PROCESSED)
  end

  # Runs after process_order has set the notice and before the parent renders
  # or redirects, so the notice is complete here.
  def redirect_after_processing(order)
    path = nil
    if order.addition_placed?
      flash[:notice] = ["Added to order ##{order.merge_target_id}.", merge_pickup_sentence(order)].compact.join(' ')
      path = admin_ticket_order_path(order.merge_target_id)
    end
    note_pickup_fallback(order)
    path
  end

  def authorize_addition
    authorize!(:add_to, TicketOrder) if params.dig(:ticket_order, :merge_target_id).present?
  end

  # The performance code posted with an order decides which performance, and
  # so which theater, the order belongs to. An order is placed on, or moved
  # to, only a performance the user may read; this runs before anything is
  # saved. A code that matches no performance is left for the action to report.
  def authorize_submitted_performance
    code = params.dig(:ticket_order, :performance_code)
    performance = Performance.find_by(performance_code: code) if code.present?
    authorize!(:read, performance) if performance
  end

  private

  # create switched a digital order with no email address to pickup
  # (DigitalTicketable#digital_ticket_without_email?): say so once the order
  # is placed. The page rendered now shows the notice, so it is discarded at
  # the end of this request rather than carried to the next one. (An addition,
  # the only order that redirects here, never falls back.)
  def note_pickup_fallback(order)
    return unless @fell_back_to_pickup && order.finalized?

    flash[:notice] = [flash[:notice], PICKUP_FALLBACK_SENTENCE].compact_blank.join(' ')
    flash.discard(:notice)
  end

  def merge_pickup_sentence(addition)
    names = addition.merge_switched_to_pickup_for
    return if names.blank?

    "#{names.to_sentence} tickets must be picked up at the box office, so this order is now box office pickup."
  end

  def apply_wheelchair_switch(assignment, value)
    result = assignment.set_wheelchair!(value)
    flash[:notice] = [wheelchair_switch_sentence(assignment.seat.location, value),
                      overflow_sentence(result.held, 'now held'),
                      overflow_sentence(result.released, 'back on sale')].compact.join(' ')
    conflicts = result.conflicts.select { |sa| sa.seat.block_code == assignment.seat.block_code }
    flash[:warning] = conflicts.map { |sa| OverflowHold.conflict_line(sa) }.join(' ') if conflicts.any?
  rescue SeatAssignment::WheelchairChangeRefused => e
    flash[:error] = e.message
  rescue StandardError => e
    Rails.logger.error("Wheelchair switch failed for TicketOrder ##{@ticket_order.id}, " \
                       "SeatAssignment ##{assignment.id}: #{e.class}: #{e.message}")
    flash[:error] = "Could not change the wheelchair space for #{assignment.seat.location}. Please try again."
  end

  def wheelchair_switch_sentence(location, value)
    case value
    when SeatAssignment::WHEELCHAIR then "Wheelchair space set for #{location}."
    when SeatAssignment::TRANSFER then "#{location}: patron transfers from a wheelchair."
    else "Wheelchair space removed from #{location}."
    end
  end

  # "Overflow seat A-09 is now held." / "Seats A-07, A-08 are back on sale.":
  # overflow seats and substitutes (OverflowHold) get a sentence each.
  def overflow_sentence(assignments, outcome)
    overflow, others = assignments.partition { |sa| sa.seat.overflow? }
    [held_seats_sentence('Overflow seat', overflow, outcome),
     held_seats_sentence('Seat', others, outcome)].compact.join(' ').presence
  end

  def held_seats_sentence(noun, assignments, outcome)
    return nil if assignments.empty?

    locations = assignments.map { |sa| sa.seat.location }.sort
    verb = locations.one? ? 'is' : 'are'
    "#{noun}#{'s' unless locations.one?} #{locations.join(', ')} #{verb} #{outcome}."
  end

  def ticket_order_params
    # merge_target_id needs :add_to (Box Office and Administrator, see
    # authorize_addition) and only starts a new addition: an existing order can
    # never become one. The public order pages never permit it.
    addition_params = action_name == 'create' ? [:merge_target_id] : []
    permitted = params.require(:ticket_order).permit(*ticket_order_common_params, *addition_params)
    # The order form posts the order's status back. A theater user changes a
    # status only through the buttons their role is given (place, hold), so a
    # status they post is not read: it could otherwise mark an order
    # cancelled, refunded or fulfilled, which are box office actions.
    permitted.delete(:status) if current_user.is_theater_user?
    permitted
  end
end
