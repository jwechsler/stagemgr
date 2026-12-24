AuthorizationMatrix.requests 'admin/productions' do
  nested = ->(key, suffix = '') { ->(w) { "/admin/theaters/#{w[key].theater_id}/productions/#{w[key].id}#{suffix}" } }
  state = ->(w) { [Production.count, Production.find(w.production_a.id).attributes.except('updated_at')] }
  body = { production: { name: 'Matrix Show Renamed' } }

  row :index, :get, '/admin/productions.json', variant: 'json', anonymous: :login, producers: :ok, staff: :ok
  row :index, :get, "/admin/theaters/#{AuthorizationMatrix::MISSING_ID}/productions",
      variant: 'a theater id no record has', anonymous: :login, producers: :not_found, staff: :not_found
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

  row :show, :get, ->(w) { "/admin/performances/#{w.performance_a.id}" },
      variant: 'performance A, short address', anonymous: :login, producers: :not_found, staff: :not_found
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
