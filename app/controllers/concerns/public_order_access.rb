# A public order page opens only for the browser session that created the
# order, or for a logged-in user who may read (to change it, update) that order. Order ids are
# sequential, so anyone else gets the same 404 whether or not the order exists.
module PublicOrderAccess
  extend ActiveSupport::Concern

  SESSION_KEY = :public_order_ids
  MAX_REMEMBERED_ORDERS = 20

  # Its own class so that only this refusal becomes a 404 page; without a
  # handler, ApplicationController's StandardError rescue would mail and redirect.
  class OrderNotAccessible < ActiveRecord::RecordNotFound; end

  included do
    # The instance variable the controller's create action builds its order in.
    class_attribute :public_order_ivar, default: :@order

    rescue_from OrderNotAccessible do
      render '/general/unavailable', formats: [:html], status: :not_found
    end
  end

  private

  # The one way a public controller loads an existing order by params[:id].
  def find_public_order(order_class)
    order = order_class.find_by(id: params[:id].to_i)
    return order if order && (remembered_public_order?(order) || staff_can_open_order?(order))

    raise OrderNotAccessible, 'Order not found'
  end

  # Around create. In an ensure, because an after_action is skipped when the
  # action raises: an order saved before a later step failed would otherwise
  # be a 404 for the buyer who just placed it.
  def remember_created_public_order
    yield
  ensure
    remember_public_order(instance_variable_get(public_order_ivar))
  end

  def remember_public_order(order)
    return unless order&.persisted?

    session[SESSION_KEY] = (remembered_public_order_ids - [order.id]).push(order.id).last(MAX_REMEMBERED_ORDERS)
  end

  def remembered_public_order?(order)
    remembered_public_order_ids.include?(order.id)
  end

  def remembered_public_order_ids
    Array(session[SESSION_KEY])
  end

  # Opening a page takes :read; any other request may change the order.
  def staff_can_open_order?(order)
    current_user.present? && can?(request.get? || request.head? ? :read : :update, order)
  end
end
