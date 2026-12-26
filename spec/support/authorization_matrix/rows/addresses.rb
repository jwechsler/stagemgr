AuthorizationMatrix.requests 'admin/addresses' do
  patron = ->(key, suffix = '') { ->(w) { "/admin/addresses/#{w[key].id}#{suffix}" } }
  state = ->(key) { ->(w) { [Address.count, Address.find(w[key].id).attributes.except('updated_at')] } }
  change = { address: { phone: '555-0100' } }
  fresh = { address: { full_name: 'Matrix Newcomer', email: 'matrix.newcomer@example.com' } }

  row :index, :get, '/admin/addresses', anonymous: :login, producers: :ok, staff: :ok
  row :index, :get, '/admin/addresses.json', variant: 'json', anonymous: :login, producers: :ok, staff: :ok
  row :autocomplete_address, :get, '/admin/addresses/autocomplete_address',
      params: { term: 'Matrix' }, anonymous: :login, producers: :ok, staff: :ok
  row :autocomplete_tag, :get, '/admin/addresses/autocomplete_tag',
      params: { term: 'M' }, anonymous: :login, producers: :ok, staff: :ok

  row :new, :get, '/admin/addresses/new', anonymous: :login, producers: :denied, staff: :ok
  row :create, :post, '/admin/addresses',
      params: fresh, unchanged: state.call(:patron_unrelated), anonymous: :login, producers: :denied, staff: :ok
  row :create, :post, '/admin/addresses',
      variant: 'empty form', unchanged: state.call(:patron_unrelated), anonymous: :login, producers: :denied
  unasserted :create, :staff, variant: 'empty form'

  row :show, :get, patron.call(:patron_order_a),
      variant: 'patron with an order at A',
      anonymous: :login, producer_own: :ok, producer_other: :denied, staff: :ok
  row :show, :get, patron.call(:patron_lgl), variant: 'patron linked to the donor database', **staff_only
  row :show, :get, patron.call(:patron_unrelated), variant: 'unrelated patron', **staff_only
  row :show, :get, patron.call(:patron_tag_a),
      variant: 'patron with a tag at A', anonymous: :login, producer_own: :ok, producer_other: :denied, staff: :ok
  row :edit, :get, patron.call(:patron_order_a, '/edit'),
      variant: 'patron with an order at A',
      anonymous: :login, producer_own: :ok, producer_other: :denied, staff: :ok
  row :edit, :get, patron.call(:patron_unrelated, '/edit'), variant: 'unrelated patron', **staff_only
  row :update, :patch, patron.call(:patron_order_a),
      variant: 'patron with an order at A', params: change, unchanged: state.call(:patron_order_a),
      anonymous: :login, producer_own: :ok, producer_other: :denied, staff: :ok
  row :update, :patch, patron.call(:patron_unrelated),
      variant: 'unrelated patron', params: change, unchanged: state.call(:patron_unrelated), **staff_only
  row :destroy, :delete, patron.call(:patron_unrelated),
      unchanged: state.call(:patron_unrelated), anonymous: :login, producers: :denied, staff: :denied
  row :lgl_sync, :post, patron.call(:patron_lgl, '/lgl_sync'), **admin_only

  missing_id :show, "/admin/addresses/#{missing}", variant: 'patron with an order at A', personas: %i[producer_other]
  missing_id :show, "/admin/addresses/#{missing}", variant: 'unrelated patron'
  missing_id :edit, "/admin/addresses/#{missing}/edit", variant: 'unrelated patron'
  missing_id :update, "/admin/addresses/#{missing}", variant: 'unrelated patron'
end

AuthorizationMatrix.requests 'admin/address_merges' do
  ids = ->(w) { { ids: [w.patron_unrelated.id, w.patron_tag_a.id] } }
  unchanged = ->(_w) { Address.count }

  row :new, :get, '/admin/address_merge/new', params: ids, **staff_only
  row :create, :post, '/admin/address_merge', params: ids, unchanged: unchanged, **staff_only
end
