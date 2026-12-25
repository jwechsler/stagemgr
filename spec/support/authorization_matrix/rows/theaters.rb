AuthorizationMatrix.requests 'admin/theaters' do
  theater = ->(key, suffix = '') { ->(w) { "/admin/theaters/#{w[key].id}#{suffix}" } }
  state = ->(key) { ->(w) { [Theater.count, Theater.find_by(id: w[key].id)&.attributes&.except('updated_at')] } }
  change = { theater: { url: 'https://matrix.example.com' } }

  row :index, :get, '/admin/theaters', anonymous: :login, producers: :ok, staff: :ok
  row :search, :get, '/admin/theaters/search', params: { q: 'Matrix' }, anonymous: :login, producers: :ok, staff: :ok
  row :autocomplete_tag, :get, '/admin/theaters/autocomplete_tag',
      params: { term: 'm' }, anonymous: :login, producers: :ok, staff: :ok
  row :new, :get, '/admin/theaters/new', **staff_only
  row :create, :post, '/admin/theaters',
      params: { theater: { name: 'Matrix New Company' } }, unchanged: state.call(:theater_a), **staff_only

  row :show, :get, theater.call(:theater_a),
      variant: 'theater A', anonymous: :login, producer_own: :ok, producer_other: :denied, staff: :ok
  row :show, :get, theater.call(:theater_b),
      variant: 'theater B', anonymous: :login, producer_own: :denied, producer_other: :ok, staff: :ok
  row :edit, :get, theater.call(:theater_a, '/edit'), **staff_only
  row :update, :patch, theater.call(:theater_a),
      params: change, unchanged: state.call(:theater_a), **staff_only
  row :destroy, :delete, theater.call(:theater_c), unchanged: state.call(:theater_c), **staff_only
  row :destroy, :delete, theater.call(:theater_a),
      variant: 'theater A', unchanged: state.call(:theater_a), **staff_only

  missing_id :show, "/admin/theaters/#{missing}", variant: 'theater A', personas: %i[producer_other]
  missing_id :show, "/admin/theaters/#{missing}", variant: 'theater B', personas: %i[producer_own]
  missing_id :edit, "/admin/theaters/#{missing}/edit"
  missing_id :update, "/admin/theaters/#{missing}"
  missing_id :destroy, "/admin/theaters/#{missing}"
end
