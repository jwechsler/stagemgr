venue = ->(_w) { FactoryBot.create(:venue) }

AuthorizationMatrix.requests 'admin/venues' do
  read = staff_only
  write = admin_only
  nobody = { anonymous: :login, producers: :denied, staff: :denied }
  resource_rows '/admin/venues', record: venue, key: :venue, attributes: { name: 'Matrix Room' },
                                 cells: write,
                                 overrides: { index: read, show: read, destroy: nobody }
end

AuthorizationMatrix.requests 'admin/seat_maps' do
  seat_map = ->(w) { venue.call(w).seat_maps.first }
  base = ->(w) { "/admin/venues/#{venue.call(w).id}/seat_maps" }
  member = ->(suffix) { ->(w) { seat_map.call(w).then { |map| "/admin/venues/#{map.venue_id}/seat_maps/#{map.id}#{suffix}" } } }

  row :index, :get, base, anonymous: :login, producers: :denied
  unasserted :index, :staff
  row :new, :get, ->(w) { "#{base.call(w)}/new" }, **staff_only
  row :create, :post, base, params: { seat_map: { name: 'Matrix Map' } }, **staff_only
  row :show, :get, member.call(''), **staff_only
  row :edit, :get, member.call('/edit'), **staff_only
  row :update, :patch, member.call(''), params: { seat_map: { name: 'Matrix Map' } }, **staff_only
  row :destroy, :delete, member.call(''), **admin_only
  row :editor, :get, member.call('/editor'), **staff_only
  row :editor_data, :get, member.call('/editor_data'), **staff_only
  row :bulk_update_seats, :post, member.call('/bulk_update_seats'), params: { seats: [] }, as: :json, **staff_only
end
