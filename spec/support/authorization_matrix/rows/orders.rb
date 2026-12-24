# The order pages every order type shares (/admin/orders/:id/...).
AuthorizationMatrix.requests 'admin/orders' do
  order = ->(key, suffix = '') { ->(w) { "/admin/orders/#{w[key].id}#{suffix}" } }
  state = ->(key) { ->(w) { Order.find(w[key].id).attributes.except('updated_at') } }

  row :index, :get, '/admin/orders', anonymous: :login, producers: :ok, staff: :ok
  row :index, :get, '/admin/orders.json', variant: 'json', anonymous: :login, producers: :ok, staff: :ok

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
