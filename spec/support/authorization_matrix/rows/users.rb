AuthorizationMatrix.requests 'admin/users' do
  subject_user = ->(w) { w.producer_other }
  kept = %w[email crypted_password status is_administrator is_box_office_user]
  unchanged = ->(w) { [User.count, User.find(w.producer_other.id).attributes.slice(*kept)] }
  not_staff = { anonymous: :login, producers: :denied, box_office: :denied }
  body = lambda do |w|
    { email: 'matrix.new.user@example.com', password: 'password', theater_ids: [w.theater_a.id] }
  end

  resource_rows '/admin/users', record: subject_user, key: :user, attributes: body, unchanged: unchanged,
                                cells: admin_only, overrides: { show: not_staff, destroy: not_staff }
  unasserted :show, :administrator
  unasserted :destroy, :administrator
end
