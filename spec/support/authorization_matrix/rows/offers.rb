AuthorizationMatrix.requests 'admin/flex_pass_offers' do
  offer = ->(key, suffix = '') { ->(w) { "/admin/flex_pass_offers/#{w[key].id}#{suffix}" } }
  state = ->(w) { [FlexPassOffer.count, FlexPassOffer.find(w.offer_only_a.id).attributes.except('updated_at')] }
  body = { flex_pass_offer: { name: 'Matrix Pass Renamed' } }
  selection = ->(w) { { ids: [w.offer_only_a.id] } }

  row :index, :get, '/admin/flex_pass_offers', anonymous: :login, producers: :ok, staff: :ok
  row :search, :get, '/admin/flex_pass_offers/search',
      params: { q: 'Matrix' }, anonymous: :login, producers: :ok, staff: :ok
  row :resolve_group, :get, '/admin/flex_pass_offers/resolve_group',
      params: { tag: 'matrix' }, anonymous: :login, producers: :ok, staff: :ok
  row :autocomplete_tag, :get, '/admin/flex_pass_offers/autocomplete_tag',
      params: { term: 'm' }, anonymous: :login, producers: :ok, staff: :ok
  row :show, :get, offer.call(:offer_only_a),
      variant: 'offer for theater A only', anonymous: :login, producer_own: :ok, producer_other: :denied, staff: :ok
  row :show, :get, offer.call(:offer_house), variant: 'house offer', **staff_only
  # The offer's outstanding passes: pass codes and pass holders.
  row :show, :get, offer.call(:offer_only_a, '.json'), variant: 'offer for theater A only, json', **staff_only
  row :new, :get, '/admin/flex_pass_offers/new', **staff_only
  row :create, :post, '/admin/flex_pass_offers', params: body, unchanged: state, **staff_only
  row :edit, :get, offer.call(:offer_only_a, '/edit'), **staff_only
  row :update, :patch, offer.call(:offer_only_a), params: body, unchanged: state, **staff_only
  row :destroy, :delete, offer.call(:offer_not_public), unchanged: state, **staff_only
  row :activate_selected, :post, '/admin/flex_pass_offers/activate_selected',
      params: selection, unchanged: state, **admin_only
  row :deactivate_selected, :post, '/admin/flex_pass_offers/deactivate_selected',
      params: selection, unchanged: state, **admin_only

  missing_id :show, "/admin/flex_pass_offers/#{missing}", variant: 'house offer'
end

AuthorizationMatrix.requests 'admin/membership_offers' do
  offer = ->(_w) { FactoryBot.create(:membership_offer) }

  resource_rows '/admin/membership_offers', record: offer, key: :membership_offer,
                                            attributes: { name: 'Matrix Membership' }, cells: admin_only,
                                            overrides: { index: staff_only, show: staff_only }
  row :search, :get, '/admin/membership_offers/search', params: { q: 'Matrix' }, **staff_only
  row :resolve_group, :get, '/admin/membership_offers/resolve_group', params: { tag: 'matrix' }, **staff_only
  row :autocomplete_tag, :get, '/admin/membership_offers/autocomplete_tag', params: { term: 'm' }, **staff_only
end

AuthorizationMatrix.requests 'admin/memberships' do
  membership = ->(_w) { FactoryBot.create(:membership) }

  resource_rows '/admin/memberships', record: membership, key: :membership, attributes: { status: 'Active' },
                                      cells: staff_only
  row :id_card, :get, ->(w) { "/admin/memberships/#{membership.call(w).id}/id_card" }, **staff_only
end

AuthorizationMatrix.requests 'admin/auto_complete' do
  row :index, :get, '/admin/auto_complete', anonymous: :login, producers: :not_found, staff: :not_found
end
