AuthorizationMatrix.requests 'admin/ticket_orders' do
  order = ->(key, suffix = '') { ->(w) { "/admin/ticket_orders/#{w[key].id}#{suffix}" } }
  state = ->(key) { ->(w) { TicketOrder.find(w[key].id).attributes.except('updated_at') } }
  logged_in = { anonymous: :login, producers: :ok, staff: :ok }

  row :index, :get, '/admin/ticket_orders', anonymous: :login, producers: :ok, staff: :ok
  row :index, :get, '/admin/ticket_orders.json', variant: 'json', anonymous: :login, producers: :ok, staff: :ok
  row :new, :get, '/admin/ticket_orders/new', anonymous: :login, producers: :ok, staff: :ok

  { 'production_production_code' => { term: 'MX' }, 'performance_performance_code' => { term: 'MX' },
    'ticket_line_item_ticket_class_code' => { term: 'G' },
    'special_offer_special_offer_code' => { term: 'O' } }.each do |name, query|
    row :"autocomplete_#{name}", :get, "/admin/ticket_orders/autocomplete_#{name}", params: query, **logged_in
  end

  { cancel: :post, convert_to_donation: :post, reprint: :get, unclaimed: :get, add_to: :get,
    split: :get, finalize_split: :patch, issue_digital_ticket: :patch,
    issue_paper_ticket: :patch }.each do |action, verb|
    row action, verb, order.call(:ticket_order_a, "/#{action}"), unchanged: state.call(:ticket_order_a), **staff_only
  end
  row :fulfill, :get, order.call(:ticket_order_a, '/fulfill'), unchanged: state.call(:ticket_order_a),
                                                               anonymous: :login, producers: :denied
  unasserted :fulfill, :staff
  row :fulfill_selected, :post, '/admin/ticket_orders/fulfill_selected',
      params: ->(w) { { ids: [w.ticket_order_a.id] } }, unchanged: state.call(:ticket_order_a), **staff_only

  missing_id :cancel, "/admin/ticket_orders/#{missing}/cancel"
end
