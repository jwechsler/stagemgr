AuthorizationMatrix.requests 'admin/ticket_orders' do
  order = ->(key, suffix = '') { ->(w) { "/admin/ticket_orders/#{w[key].id}#{suffix}" } }
  state = ->(key) { ->(w) { TicketOrder.find(w[key].id).attributes.except('updated_at') } }
  logged_in = { anonymous: :login, producers: :ok, staff: :ok }

  row :index, :get, '/admin/ticket_orders', anonymous: :login, producers: :ok, staff: :ok
  row :index, :get, '/admin/ticket_orders.json', variant: 'json', anonymous: :login, producers: :ok, staff: :ok
  row :new, :get, '/admin/ticket_orders/new', anonymous: :login, producers: :ok, staff: :ok

  # A theater user's own orders: order A is producer_own's, order B producer_other's.
  own_a = { anonymous: :login, producer_own: :ok, producer_other: :denied, staff: :ok }
  own_b = { anonymous: :login, producer_own: :denied, producer_other: :ok, staff: :ok }
  row :new_for_production, :post, '/admin/ticket_orders/new_for_production',
      params: ->(w) { { new_production_id: w.production_a.id } }, variant: 'production A', **own_a
  # The posted performance code decides the theater a new order belongs to.
  row :create, :post, '/admin/ticket_orders',
      variant: 'performance A',
      params: lambda { |w|
        { production_id: w.production_a.id, submit_action: 'Update Note',
          ticket_order: { performance_code: w.performance_a.performance_code } }
      }, **own_a
  row :show, :get, order.call(:ticket_order_a), variant: 'order A', **own_a
  row :show, :get, order.call(:ticket_order_b), variant: 'order B', **own_b
  # Both orders are settled, so their edit address answers by sending the
  # user on to the show address; that must not happen before the order is
  # checked against the user.
  row :edit, :get, order.call(:ticket_order_a, '/edit'), variant: 'order A', **own_a
  row :edit, :get, order.call(:ticket_order_b, '/edit'), variant: 'order B', **own_b
  row :update, :patch, order.call(:ticket_order_b),
      variant: 'order B', params: { submit_action: 'Update Note', ticket_order: { hold_under: 'Matrix' } },
      unchanged: state.call(:ticket_order_b), **own_b
  row :update_notes, :post, order.call(:ticket_order_b, '/update_notes'),
      variant: 'order B', params: { notes: 'Matrix note', ticket_order: { hold_under: 'Matrix' } },
      unchanged: state.call(:ticket_order_b), **own_b
  row :set_wheelchair, :patch, order.call(:ticket_order_b, '/set_wheelchair'),
      variant: 'order B', unchanged: state.call(:ticket_order_b), **own_b
  row :resend_confirmation, :get, order.call(:ticket_order_b, '/resend_confirmation'), variant: 'order B', **own_b
  row :cancel_held_during_seating, :post, order.call(:ticket_order_b, '/cancel_held_during_seating'),
      variant: 'order B', unchanged: state.call(:ticket_order_b), **own_b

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
  missing_id :show, "/admin/ticket_orders/#{missing}", variant: 'order A', personas: %i[producer_other]
  missing_id :show, "/admin/ticket_orders/#{missing}", variant: 'order B', personas: %i[producer_own]
  missing_id :edit, "/admin/ticket_orders/#{missing}/edit", variant: 'order B', personas: %i[producer_own]
  missing_id :update, "/admin/ticket_orders/#{missing}", variant: 'order B', personas: %i[producer_own]
  missing_id :new_for_production, '/admin/ticket_orders/new_for_production',
             variant: 'production A', personas: %i[producer_other]
end
