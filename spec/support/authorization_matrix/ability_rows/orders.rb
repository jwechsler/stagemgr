# Ability matrix rows. See spec/models/ability_matrix_spec.rb.
AuthorizationMatrix.ability 'Ticket orders' do
  check :cancel, :ticket_order_a, allow: %i[staff], deny: %i[anonymous producers]
  check :refund, :ticket_order_a, allow: %i[staff], deny: %i[anonymous producers]
  check :exchange, :ticket_order_a, allow: %i[staff], deny: %i[anonymous producers]
  check :add_to, :ticket_order_a, allow: %i[staff], deny: %i[anonymous producers]
  check :reprint, :ticket_order_a, allow: %i[staff], deny: %i[anonymous producers]
  check :fulfill, :ticket_order_a, allow: %i[staff], deny: %i[anonymous producers]
  check :split, :ticket_order_a, allow: %i[staff], deny: %i[anonymous producers]
  check :convert_to_donation, :ticket_order_a, allow: %i[staff], deny: %i[anonymous producers]
  check :issue_digital_ticket, :ticket_order_a, allow: %i[staff], deny: %i[anonymous producers]
  check :issue_paper_ticket, :ticket_order_a, allow: %i[staff], deny: %i[anonymous producers]
  check :mark_unclaimed, :ticket_order_a, allow: %i[staff], deny: %i[anonymous producers]
  check :hold, :ticket_order_a, allow: %i[staff], deny: %i[anonymous producers]
  check :delete, :ticket_order_a, allow: %i[administrator], deny: %i[anonymous producers box_office]
  check :create, TicketOrder, allow: %i[producers staff], deny: %i[anonymous]
  check :new_for_production, TicketOrder, allow: %i[producers staff], deny: %i[anonymous]
  check :hold_existing, TicketOrder, allow: %i[producers staff], deny: %i[anonymous]
  check :sell_past_performances, TicketOrder, allow: %i[staff], deny: %i[anonymous producers]
  check :process_orders_in_season_seating, TicketOrder, allow: %i[staff], deny: %i[anonymous producers]
  check :review, Order, allow: %i[staff], deny: %i[anonymous producers]
  check :fulfill_selected, Order, allow: %i[staff], deny: %i[anonymous producers]
  check :modify_service_items, Order, allow: %i[staff], deny: %i[anonymous producers]
  check :seat_unlimited, SeatAssignment, allow: %i[producers staff], deny: %i[anonymous]
  check :view_backend_classes, TicketClassAllocation, allow: %i[producers staff], deny: %i[anonymous]
end

AuthorizationMatrix.ability 'Donation orders' do
  check :update, :donation_order_a, allow: %i[staff], deny: %i[anonymous producers]
  check :cancel, :donation_order_a, allow: %i[staff], deny: %i[anonymous producers]
  check :refund, :donation_order_a, allow: %i[staff], deny: %i[anonymous producers]
  check :fulfill, :donation_order_a, allow: %i[staff], deny: %i[anonymous producers]
  check :delete, :donation_order_a, allow: %i[staff], deny: %i[anonymous producers]
  check :create, DonationOrder, allow: %i[staff], deny: %i[anonymous producers]
end

AuthorizationMatrix.ability 'Flex pass and membership orders' do
  check :read, :flex_pass_order, allow: %i[staff], deny: %i[anonymous producers]
  check :update, :flex_pass_order, allow: %i[staff], deny: %i[anonymous producers]
  check :cancel, :flex_pass_order, allow: %i[staff], deny: %i[anonymous producers]
  check :fulfill, :flex_pass_order, allow: %i[staff], deny: %i[anonymous producers]
  check :delete, :flex_pass_order, allow: %i[administrator], deny: %i[anonymous producers box_office]
  check :create, FlexPassOrder, allow: %i[staff], deny: %i[anonymous producers]
  check :create, MembershipOrder, allow: %i[staff], deny: %i[anonymous producers]
  check :read, MembershipOrder, allow: %i[staff], deny: %i[anonymous producers]
  check :delete, MembershipOrder, allow: %i[administrator], deny: %i[anonymous producers box_office]
end
