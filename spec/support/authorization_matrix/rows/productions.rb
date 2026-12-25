AuthorizationMatrix.requests 'admin/productions' do
  nested = ->(key, suffix = '') { ->(w) { "/admin/theaters/#{w[key].theater_id}/productions/#{w[key].id}#{suffix}" } }
  state = ->(w) { [Production.count, Production.find(w.production_a.id).attributes.except('updated_at')] }
  body = { production: { name: 'Matrix Show Renamed' } }

  row :index, :get, '/admin/productions.json', variant: 'json', anonymous: :login, producers: :ok, staff: :ok
  # A theater's own list of productions: theater A is producer_own's.
  own_a = { anonymous: :login, producer_own: :ok, producer_other: :denied, staff: :ok }
  row :index, :get, ->(w) { "/admin/theaters/#{w.theater_a.id}/productions" }, variant: 'theater A', **own_a
  row :index, :get, ->(w) { "/admin/theaters/#{w.theater_a.id}/productions.json" },
      variant: 'theater A, json', **own_a
  row :index, :get, "/admin/theaters/#{AuthorizationMatrix::MISSING_ID}/productions",
      variant: 'a theater id no record has', anonymous: :login, producers: :denied, staff: :not_found
  row :search, :get, '/admin/productions/search',
      params: { q: 'Matrix', scope: 'reports' }, anonymous: :login, producers: :ok, staff: :ok
  row :resolve_group, :get, '/admin/productions/resolve_group',
      params: { scope: 'reports', group_key: 'none' }, anonymous: :login, producers: :ok, staff: :ok
  row :show, :get, nested.call(:production_a),
      variant: 'production A', anonymous: :login, producer_own: :ok, producer_other: :denied, staff: :ok
  row :allocation_sync_status, :get, nested.call(:production_a, '/allocation_sync_status'),
      anonymous: :login, producer_own: :ok, producer_other: :denied, staff: :ok
  row :new, :get, ->(w) { "/admin/theaters/#{w.theater_a.id}/productions/new" }, **staff_only
  row :create, :post, ->(w) { "/admin/theaters/#{w.theater_a.id}/productions" },
      params: body, unchanged: state, **staff_only
  row :edit, :get, nested.call(:production_a, '/edit'), **staff_only
  row :update, :patch, nested.call(:production_a), params: body, unchanged: state, **staff_only
  row :destroy, :delete, nested.call(:production_c), unchanged: state, **admin_only

  missing_id :show, ->(w) { "/admin/theaters/#{w.theater_a.id}/productions/#{missing}" },
             variant: 'production A', personas: %i[producer_other]
  missing_id :index, "/admin/theaters/#{missing}/productions", variant: 'theater A', personas: %i[producer_other]
  missing_id :index, "/admin/theaters/#{missing}/productions.json",
             variant: 'theater A, json', personas: %i[producer_other]
end

AuthorizationMatrix.requests 'admin/performances' do
  nested = lambda do |key, suffix = ''|
    lambda do |w|
      production = w[key].production
      "/admin/theaters/#{production.theater_id}/productions/#{production.id}/performances/#{w[key].id}#{suffix}"
    end
  end
  base = ->(w) { "/admin/theaters/#{w.theater_a.id}/productions/#{w.production_a.id}/performances" }
  state = ->(w) { [Performance.unscoped.count, Performance.unscoped.find(w.performance_a.id).attributes.except('updated_at')] }
  body = { performance: { status: Performance::PERFORMANCE_STATUSES.first } }

  # A production's list of performances. The page itself does not render for
  # anyone it is shown to (it links to a route that does not exist), so only
  # its refusals are asserted; the list is read through the json address.
  row :index, :get, base, variant: 'production A', anonymous: :login, producer_other: :denied
  unasserted :index, :producer_own, :staff, variant: 'production A'
  row :index, :get, ->(w) { "#{base.call(w)}.json" },
      variant: 'production A, json', anonymous: :login, producer_own: :ok, producer_other: :denied, staff: :ok
  row :show, :get, ->(w) { "/admin/performances/#{w.performance_a.id}" },
      variant: 'performance A, short address', anonymous: :login, producers: :denied, staff: :not_found
  row :show, :get, nested.call(:performance_a),
      variant: 'performance A', anonymous: :login, producer_own: :ok, producer_other: :denied, staff: :ok
  row :seating_quickview, :get, ->(w) { "/admin/performances/#{w.performance_a.id}/seating_quickview" },
      variant: 'performance A', anonymous: :login, producer_own: :ok, producer_other: :denied, staff: :ok
  row :new, :get, ->(w) { "#{base.call(w)}/new" }, **staff_only
  row :create, :post, base, params: body, unchanged: state, anonymous: :login, producers: :denied
  unasserted :create, :staff
  row :edit, :get, nested.call(:performance_a, '/edit'), **staff_only
  row :update, :patch, nested.call(:performance_a), params: body, unchanged: state, **staff_only
  row :destroy, :delete, nested.call(:performance_a), unchanged: state, **staff_only
  row :duplicate, :get, nested.call(:performance_a, '/duplicate'), unchanged: state, **staff_only
  row :email_attendees_form, :get, nested.call(:performance_a, '/email_attendees_form'), **staff_only
  row :send_broadcast, :post, nested.call(:performance_a, '/send_broadcast'), **staff_only
  row :release_held_seats, :post, nested.call(:performance_a, '/release_held_seats'), unchanged: state, **staff_only

  missing_id :index, ->(w) { "/admin/theaters/#{w.theater_a.id}/productions/#{missing}/performances.json" },
             variant: 'production A, json', personas: %i[producer_other]
  missing_id :show, ->(w) { "/admin/theaters/#{w.theater_a.id}/productions/#{w.production_a.id}/performances/#{missing}" },
             variant: 'performance A', personas: %i[producer_other]
  missing_id :seating_quickview, "/admin/performances/#{missing}/seating_quickview",
             variant: 'performance A', personas: %i[producer_other]
end

AuthorizationMatrix.requests 'admin/ticket_classes' do
  base = ->(w) { "/admin/theaters/#{w.theater_a.id}/productions/#{w.production_a.id}/ticket_classes" }
  member = ->(suffix = '') { ->(w) { "#{base.call(w)}/#{w.ticket_class_a.id}#{suffix}" } }
  body = { ticket_class: { class_name: 'Matrix Class' } }

  row :index, :get, base, **staff_only
  row :new, :get, ->(w) { "#{base.call(w)}/new" }, **staff_only
  row :create, :post, base, params: body, **staff_only
  row :edit, :get, member.call('/edit'), **staff_only
  row :update, :patch, member.call, params: body, **staff_only
  row :destroy, :delete, member.call, **staff_only
end

AuthorizationMatrix.requests 'admin/festivals' do
  festival = ->(_w) { FactoryBot.create(:festival) }
  logged_in = { anonymous: :login, producers: :ok, staff: :ok }

  resource_rows '/admin/festivals', record: festival, key: :festival, attributes: { name: 'Matrix Festival' },
                                    cells: staff_only,
                                    overrides: { index: logged_in, show: logged_in, destroy: admin_only }
end

AuthorizationMatrix.requests 'admin/service_line_items' do
  row :destroy, :delete, ->(w) { "/admin/service_line_items/#{FactoryBot.create(:service_line_item, order: w.ticket_order_a).id}" },
      **staff_only
end
