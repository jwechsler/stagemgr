# Which action links the admin order pages offer.
module Admin::OrderActionsHelper
  # Whether the ticket order form offers Cancel Order through
  # cancel_held_during_seating: a saved order that is on hold or being
  # processed, for a production in season seating (the conditions
  # Admin::TicketOrdersController applies), and a user who may use that action
  # on this order.
  def can_cancel_held_during_seating?(order)
    order.persisted? && (order.held? || order.processing?) &&
      order.performance&.production&.season_seating? == true &&
      can?(:cancel_held_during_seating, order)
  end
end
