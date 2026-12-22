class FlexPassOrdersController < ApplicationController
  layout Rails.configuration.x.server_config['ext_site_wrapper']
  include OrdersHelper
  include FlexPassOrdersHelper
  include PublicOrderCheckout
  include PublicOrderAccess

  before_action :find_order, only: %i[show edit update destroy confirm]
  before_action :redirect_to_proper_action, only: %i[edit show]
  after_action -> { remember_public_order(@order) }, only: :create

  respond_to :html, :xml, :json

  def show; end
  def show; end
  def new; end

  def confirm; end

  def edit; end

  def create
    @order = FlexPassOrder.new(flex_pass_order_params)
    @order.status = Order::NEW
    @order.ip_address = request.remote_ip
    @order.save if public_order_acceptable?(@order)
    create_or_update
  end

  def update
    # Before assigning: assigning nested line items can already write to the order.
    return render('/flex_pass_orders/show') unless @order.editable?

    @order.assign_attributes(flex_pass_order_params)
    @order.save if public_order_acceptable?(@order)
    @order.ip_address = request.remote_ip
    create_or_update
  end

  def confirm; end

  private

  def create_or_update
    respond_to do |format|
      if public_order_acceptable?(@order) && validate_web_order(@order) && process_order(@order, Order::PROCESSED)
        format.html { render '/flex_pass_orders/show' }
      elsif @order.new_record?
        # Refused before it was saved: there is no order page to go back to.
        format.html { render '/flex_pass_orders/edit' }
      else
        format.html { redirect_to @order }
      end
    end
  end

  def flex_pass_order_params
    params.require(:flex_pass_order).permit(*public_flex_pass_order_params)
  end

  def find_order
    @order = find_public_order(FlexPassOrder)
  end

  def redirect_to_proper_action
    if @order.editable?
      redirect_to(edit_flex_pass_order_path(@order)) if params[:action] != 'edit'
    elsif params[:action] != 'show'
      redirect_to(flex_pass_order_path(@order))
    end
  end
end
