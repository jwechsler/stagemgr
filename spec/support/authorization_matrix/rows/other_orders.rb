AuthorizationMatrix.requests 'admin/donation_orders' do
  order = ->(key, suffix = '') { ->(w) { "/admin/donation_orders/#{w[key].id}#{suffix}" } }
  state = ->(key) { ->(w) { DonationOrder.find(w[key].id).attributes.except('updated_at') } }

  row :index, :get, '/admin/donation_orders', anonymous: :login, producers: :ok, staff: :ok
  row :show, :get, order.call(:donation_order_a),
      variant: 'order A', anonymous: :login, producer_own: :ok, producer_other: :denied, staff: :ok
  row :show, :get, order.call(:donation_order_b),
      variant: 'order B', anonymous: :login, producer_own: :denied, producer_other: :ok, staff: :ok
  row :new, :get, '/admin/donation_orders/new', anonymous: :login, producers: :denied
  row :create, :post, '/admin/donation_orders',
      params: { donation_order: { campaign: 'Matrix' } }, anonymous: :login, producers: :denied
  row :edit, :get, order.call(:donation_order_a, '/edit'), **staff_only
  row :update, :patch, order.call(:donation_order_a),
      params: { donation_order: { campaign: 'Matrix' } }, unchanged: state.call(:donation_order_a),
      anonymous: :login, producers: :denied
  row :cancel, :post, order.call(:donation_order_a, '/cancel'), unchanged: state.call(:donation_order_a), **staff_only
  row :fulfill, :get, order.call(:donation_order_a, '/fulfill'),
      unchanged: state.call(:donation_order_a), anonymous: :login, producers: :denied
  %i[new create update fulfill].each { |action| unasserted action, :staff }
  row :fulfill_selected, :post, '/admin/donation_orders/fulfill_selected',
      params: ->(w) { { ids: [w.donation_order_a.id] } }, unchanged: state.call(:donation_order_a), **staff_only

  missing_id :edit, "/admin/donation_orders/#{missing}/edit"
  missing_id :show, "/admin/donation_orders/#{missing}", variant: 'order A', personas: %i[producer_other]
  missing_id :show, "/admin/donation_orders/#{missing}", variant: 'order B', personas: %i[producer_own]
end

AuthorizationMatrix.requests 'admin/flex_pass_orders' do
  order = ->(suffix = '') { ->(w) { "/admin/flex_pass_orders/#{w.flex_pass_order.id}#{suffix}" } }
  state = ->(w) { FlexPassOrder.find(w.flex_pass_order.id).attributes.except('updated_at') }

  row :index, :get, '/admin/flex_pass_orders', **staff_only
  row :create, :post, '/admin/flex_pass_orders',
      params: { commit: 'Update Note', flex_pass_order: { notes: 'Matrix' } }, anonymous: :login, producers: :denied
  unasserted :create, :staff
  row :show, :get, order.call, **staff_only
  row :edit, :get, order.call('/edit'), **staff_only
  row :update, :patch, order.call,
      params: { submit_action: 'Update Note', flex_pass_order: { notes: 'Matrix' } }, unchanged: state, **staff_only

  missing_id :show, "/admin/flex_pass_orders/#{missing}"
end

AuthorizationMatrix.requests 'admin/flex_pass_offer_orders' do
  base = ->(w) { "/admin/flex_pass_offers/#{w.offer_house.id}/orders" }

  row :new, :get, ->(w) { "#{base.call(w)}/new" }, **staff_only
end

AuthorizationMatrix.requests 'admin/membership_orders' do
  membership_order = ->(_w) { FactoryBot.create(:membership_order) }
  member = ->(suffix = '') { ->(w) { "/admin/membership_orders/#{membership_order.call(w).id}#{suffix}" } }

  row :index, :get, '/admin/membership_orders', anonymous: :login, producers: :denied, staff: :not_found
  row :new, :get, '/admin/membership_orders/new', anonymous: :login, producers: :denied
  row :create, :post, '/admin/membership_orders',
      params: { membership_order: { notes: 'Matrix' } }, anonymous: :login, producers: :denied
  row :show, :get, member.call, **staff_only
  row :edit, :get, member.call('/edit'), **staff_only
  row :update, :patch, member.call, params: { membership_order: { notes: 'Matrix' } }, **staff_only
  row :cancel, :get, member.call('/cancel'), anonymous: :login, producers: :denied
  row :reactivate, :get, member.call('/reactivate'), anonymous: :login, producers: :denied
  row :update_seating, :post, member.call('/update_seating'), anonymous: :login, producers: :denied
  %i[new create cancel reactivate update_seating].each { |action| unasserted action, :staff }
end

AuthorizationMatrix.requests 'admin/membership_offer_orders' do
  base = ->(_w) { "/admin/membership_offers/#{FactoryBot.create(:membership_offer).id}/orders" }

  row :index, :get, base, anonymous: :login, producers: :denied, staff: :not_found
  row :new, :get, ->(w) { "#{base.call(w)}/new" }, **staff_only
end
