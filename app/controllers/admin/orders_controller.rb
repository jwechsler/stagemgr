class Admin::OrdersController < Admin::ApplicationController
  authorize_resource
  # lgl_replicate is authorized as the LGL sync (admins), not as an Order action.
  skip_authorize_resource only: :lgl_replicate

  include OrdersHelper

  before_action :find_order,
                except: %i[index new create update fulfill_selected
                           autocomplete_service_item_templates_name]
  # The class-level check above runs before the order is loaded and says only
  # that the user may use the action at all. This one asks about the order
  # itself, before anything is done with it or said about it.
  before_action :authorize_loaded_order, except: :lgl_replicate
  # The order forms name what to do with the order in the button pressed. The
  # button that fulfills an order (and prints its tickets) is for whoever may
  # fulfill orders, on every order controller that inherits from this one.
  before_action :authorize_fulfilling_by_button, only: %i[create update]
  before_action :redirect_edits_to_proper_action, only: %i[show edit]

  LGL_DONATIONS_ONLY = 'Only donations are sent to LGL as gifts'
  DIGITAL_FULFILLED_BY_SCAN = 'A digital ticket order is fulfilled by scanning its code at the door. ' \
                              'Use Issue Paper Ticket first to print it.'

  VALID_SEARCH_COLUMNS = [
    'orders.id',
    'display_code',
    'addresses.last_name',
    'addresses.first_name',
    'orders.status'
  ]

  def index
    respond_to do |format|
      format.html
      format.json do
        render json: OrdersDatatable.new(params, view_context: view_context, current_user: current_user)
      end
    end
  end

  def show
    flash.keep
    case @order
    when MembershipOrder
      redirect_to url_for(controller: :membership_orders, action: :show, id: @order.id)
    when TicketOrder
      redirect_to url_for(controller: :ticket_orders, action: :show, id: @order.id)
    when DonationOrder
      redirect_to url_for(controller: :donation_orders, action: :show, id: @order.id)
    when FlexPassOrder
      redirect_to url_for(controller: :flex_pass_orders, action: :show, id: @order.id)
    end
  end

  def fulfill_selected
    params[:commit] = 'Fulfill'
    ids = params[:ids]
    orders = Order.where(id: params[:ids])
    logger.debug("Fulfill #{ids}")
    statuses = {}
    orders.each { |order| statuses[order.id] = fulfill_one_selected(order) }
    render json: statuses.to_json
  end

  def unclaim_selected
    params[:commit] = 'Unclaimed'
    orders = Order.find(params[:ids])
    logger.info params[:ids].to_s
    statuses = {}
    orders.each do |order|
      if order.status == 'Fulfilled'
        order.transition_to!(Order::UNCLAIMED)
        statuses[order.id] = { success: true }
      else
        statuses[order.id] = { success: false, message: "Only 'Fulfilled' orders can be unclaimed" }
      end
    end
    render json: statuses.to_json
  end

  # A digital ticket order is fulfilled only by a door scan; staff who need paper
  # use Issue Paper Ticket first, which makes it a pickup order.
  def fulfill
    params[:commit] = 'Fulfill'
    if @order.is_a?(TicketOrder) && @order.digital_ticket?
      flash[:error] = DIGITAL_FULFILLED_BY_SCAN
    else
      process_order(@order, Order::FULFILLED)
    end
    show
  end

  # Marks a ticket order fulfilled with no print job, for staff handing out
  # tickets from the Print Tickets list while a printer is unavailable.
  def fulfill_without_printing
    error = fulfill_without_printing_error(@order)
    if error
      flash[:error] = error
    else
      @order.fulfill_without_printing!
      flash[:notice] = 'Order marked fulfilled. No tickets were printed.'
    end
    redirect_to admin_order_path(@order)
  rescue ActiveRecord::RecordInvalid => e
    logger.error("Order #{@order.id} could not be fulfilled without printing: #{e.message}")
    flash[:error] = "The order could not be marked fulfilled: #{e.record.errors.full_messages.to_sentence}"
    redirect_to admin_order_path(@order)
  end

  def edit
    case @order
    when TicketOrder
      flash.keep
      redirect_to(controller: :ticket_orders, action: :show, id: @order.id)
    when FlexPassOrder
      flash.keep
      redirect_to(controller: :flex_pass_orders, action: :show, id: @order.id)
    when DonationOrder
      flash.keep
      redirect_to(controller: :donation_orders, action: :show, id: @order.id)
    end
  end

  def update_notes
    update_order_notes_from_params(@order, params)
    flash[:notice] = 'Note updated.' if @order.save
    redirect_to action: 'show', id: @order.id
  end

  def unclaimed
    @order.unclaimed!
    redirect_to admin_order_path(@order)
  end

  def cancel
    if @order.cancel!
      flash[:notice] = @order.errors[:info].to_sentence if @order.errors[:info].present?
      redirect_to action: 'index', controller: 'admin/orders'
    else
      flash[:error] = @order.errors.full_messages.to_sentence
      redirect_to action: 'edit', id: @order.id
    end
  end

  # POST /admin/orders/1/lgl_replicate
  # Only queues the job, which decides whether to write or adopt the gift, so
  # pressing it again is safe. Never calls Little Green Light in the request.
  def lgl_replicate
    authorize! :manage, :lgl_sync
    return redirect_to(admin_order_path(@order), alert: LGL_DONATIONS_ONLY) unless @order.is_a?(DonationOrder)

    order_page = admin_donation_order_path(@order)
    return redirect_to(order_page, alert: Admin::LglSyncController::NOT_CONFIGURED) unless Lgl.enabled?

    Resque.enqueue(LglReplicateDonationJob, @order.id)
    redirect_to(order_page, notice: "Queued the LGL gift for order ##{@order.id}")
  end

  protected

  # for non-editable orders, redirect to 'show' when edit requested
  def redirect_edits_to_proper_action
    if @order.editable? && params[:action].eql?('show')
      flash.keep
      redirect_to action: 'edit', id: @order.id
    elsif !@order.editable? && params[:action].eql?('edit')
      flash.keep
      redirect_to action: 'show', id: @order.id
    end
  end

  # after setting up the record, run the processing based on commit.
  # If no :commit value, and order status has not changed, then just save
  #
  # The new status comes from params[:submit_action] || params[:commit], which
  # maps to a status. template_by_order_status picks the template to display
  # post-processing.
  #
  # @order [Order] order to process
  def create_or_update(order)
    order.box_office_sale = true
    order.manual_authorization_allowed = can?(:confirm_credit_card, Order)
    new_state = convert_button_label_to_state(params[:submit_action] || params[:commit])
    if new_state.blank?
      simple_save(order)
    else
      process_order(order, new_state) # Either way the process goes, we pick the display by current status
      redirect_path = redirect_after_processing(order)
      return redirect_to(redirect_path) if redirect_path

      respond_to do |format|
        format.html { render template_by_order_status(order) }
      end
    end
  end

  # Override to leave the order page for somewhere else once processing is
  # done (TicketOrdersController: a placed Add to Order goes to its target).
  def redirect_after_processing(_order)
    nil
  end

  # render the template refered to by template_by_order_status for the order
  #
  # @order [Order] order to evaluate
  def render_by_status(order)
    respond_to do |format|
      format.html { render template_by_order_status(order) }
    end
  end

  # attempts a save, then displays the allowed edit or show page
  def simple_save(order)
    order.save
    render_by_status(order)
  end

  # edit while the order is still editable, show once it is not
  def template_by_order_status(order)
    if order.editable?
      'edit'
    else
      'show'
    end
  end

  private

  # Why Fulfill without printing cannot run on +order+, or nil when it can.
  def fulfill_without_printing_error(order)
    return 'Only a ticket order can be fulfilled without printing.' unless order.is_a?(TicketOrder)
    return DIGITAL_FULFILLED_BY_SCAN if order.digital_ticket?
    return nil if order.fulfillable?

    "Only a processed or unclaimed order can be fulfilled. This order is #{order.status_display.downcase}."
  end

  # One order's entry in fulfill_selected's JSON. A digital ticket order is
  # fulfilled only by a door scan, never by bulk printing, so it is skipped.
  def fulfill_one_selected(order)
    return { success: false, skipped: 'digital' } if order.is_a?(TicketOrder) && order.digital_ticket?
    return { success: false } unless [Order::PROCESSED, Order::FULFILLED].include?(order.status)

    order.transition_to!(Order::FULFILLED)
    { success: true }
  end

  def authorize_fulfilling_by_button
    label = params[:submit_action] || params[:commit]
    return unless label.is_a?(String) && FULFILL_BUTTON_LABELS.include?(label.downcase)

    authorize!(:fulfill, Order)
  end

  def authorize_loaded_order
    authorize!(action_name.to_sym, @order) if @order
  end

  def find_order
    @order = Order.find(params[:id]) if params[:id].present?
    @order&.box_office_sale = true
  end
end
