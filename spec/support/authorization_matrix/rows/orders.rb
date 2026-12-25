# The order pages every order type shares (/admin/orders/:id/...).
AuthorizationMatrix.requests 'admin/orders' do
  order = ->(key, suffix = '') { ->(w) { "/admin/orders/#{w[key].id}#{suffix}" } }
  state = ->(key) { ->(w) { Order.find(w[key].id).attributes.except('updated_at') } }

  row :index, :get, '/admin/orders', anonymous: :login, producers: :ok, staff: :ok
  row :index, :get, '/admin/orders.json', variant: 'json', anonymous: :login, producers: :ok, staff: :ok

  # Theater A's orders through the shared pages: producer_own's, not producer_other's.
  held_donation = ->(w) { FactoryBot.create(:donation_order, theater: w.theater_a, status: Order::HOLD) }
  note = ->(kind) { { notes: 'Matrix note', kind => { hold_under: 'Matrix' } } }
  own_a = { anonymous: :login, producer_own: :ok, producer_other: :denied, staff: :ok }
  row :show, :get, order.call(:ticket_order_a), variant: 'ticket order A', **own_a
  row :show, :get, order.call(:donation_order_a), variant: 'donation order A', **own_a
  row :show, :get, ->(w) { "/admin/orders/#{held_donation.call(w).id}" },
      variant: 'donation order A, still editable', **own_a
  row :show, :get, order.call(:flex_pass_order), variant: 'flex pass order', **staff_only
  row :edit, :get, order.call(:ticket_order_a, '/edit'), variant: 'ticket order A', **own_a
  row :update_notes, :post, order.call(:ticket_order_a, '/update_notes'),
      variant: 'ticket order A', params: note.call(:ticket_order), unchanged: state.call(:ticket_order_a), **own_a
  row :update_notes, :post, order.call(:donation_order_a, '/update_notes'),
      variant: 'donation order A', params: note.call(:donation_order), unchanged: state.call(:donation_order_a),
      **own_a

  row :cancel, :post, order.call(:ticket_order_a, '/cancel'), unchanged: state.call(:ticket_order_a), **staff_only
  row :fulfill, :get, order.call(:ticket_order_a, '/fulfill'), unchanged: state.call(:ticket_order_a), **staff_only
  row :fulfill, :post, order.call(:ticket_order_a, '/fulfill'),
      variant: 'post', unchanged: state.call(:ticket_order_a), **staff_only
  row :fulfill_without_printing, :post, order.call(:ticket_order_a, '/fulfill_without_printing'),
      unchanged: state.call(:ticket_order_a), **staff_only
  row :unclaimed, :get, order.call(:ticket_order_a, '/unclaimed'),
      unchanged: state.call(:ticket_order_a), **staff_only
  row :fulfill_selected, :post, '/admin/orders/fulfill_selected',
      params: ->(w) { { ids: [w.ticket_order_a.id] } }, unchanged: state.call(:ticket_order_a), **staff_only
  row :unclaim_selected, :post, '/admin/orders/unclaim_selected',
      params: ->(w) { { ids: [w.ticket_order_a.id] } }, unchanged: state.call(:ticket_order_a), **staff_only
  row :lgl_replicate, :post, order.call(:donation_order_a, '/lgl_replicate'), **admin_only

  missing_id :cancel, "/admin/orders/#{missing}/cancel"
  missing_id :show, "/admin/orders/#{missing}", variant: 'ticket order A', personas: %i[producer_other]
  missing_id :edit, "/admin/orders/#{missing}/edit", variant: 'ticket order A', personas: %i[producer_other]
  missing_id :update_notes, "/admin/orders/#{missing}/update_notes",
             variant: 'ticket order A', personas: %i[producer_other]
end

AuthorizationMatrix.requests 'admin/exchange_ticket_orders' do
  base = ->(w) { "/admin/ticket_orders/#{w.ticket_order_a.id}/exchange_ticket_orders" }

  row :new, :get, ->(w) { "#{base.call(w)}/new" }, **staff_only
  row :create, :post, base, params: { ticket_order: { performance_code: '' } }, **staff_only

  missing_id :new, "/admin/ticket_orders/#{missing}/exchange_ticket_orders/new"
end

AuthorizationMatrix.requests 'admin/refund_orders' do
  row :new, :get, ->(w) { "/admin/orders/#{w.ticket_order_a.id}/refund_orders/new" }, **staff_only
  row :create, :post, ->(w) { "/admin/orders/#{w.ticket_order_a.id}/refund_orders" }, **staff_only
end

AuthorizationMatrix.requests 'admin/order_reviews' do
  %i[discount mark_refunded resolve].each do |action|
    row action, :post, ->(w) { "/admin/orders/#{w.ticket_order_a.id}/review/#{action}" }, **staff_only
  end
end
