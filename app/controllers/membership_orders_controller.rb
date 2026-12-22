class MembershipOrdersController < ApplicationController
  layout Rails.configuration.x.server_config['ext_site_wrapper']
  include OrdersHelper
  include MembershipOrdersHelper
  include PublicOrderCheckout
  include PublicOrderAccess

  before_action :find_order, only: %i[show edit update confirm]
  after_action -> { remember_public_order(@order) }, only: :create

  def payment_types_for(order, frontend = true)
    types = super
    types.grep(CreditCardPaymentType)
  end

  def show; end

  def new
    @order = build_membership_order(params[:membership_offer_id].to_i)
  end

  def edit; end

  def confirm; end

  def create
    @order = MembershipOrder.new(membership_order_params)
    @order.status = Order::NEW
    update_or_create
  end

  def update
    # Before assigning: assigning nested line items can already write to the order.
    return render('/membership_orders/confirm') unless @order.editable?

    @order.assign_attributes(membership_order_params)
    @order.save if public_order_acceptable?(@order)
    update_or_create
  end

  def checkout; end

  protected

  def find_order
    @order = find_public_order(MembershipOrder)
  end

  def update_or_create
    respond_to do |format|
      if public_order_acceptable?(@order) && validate_web_order(@order) && process_order(@order, Order::PROCESSED)
        flash[:info] = "You've been successfully set up for your #{@order.membership_offer.name}."
        format.html { render '/membership_orders/confirm' }
      else
        format.html { render '/membership_orders/edit' }
      end
    end
  end

  def membership_order_params
    params.require(:membership_order).permit(*public_membership_order_params)
  end
end
