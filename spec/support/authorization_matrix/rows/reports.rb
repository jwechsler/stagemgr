AuthorizationMatrix.requests 'admin/reports' do
  query = lambda do |w|
    day = Date.current.iso8601
    { report: { production_id: w.production_a.id, week_ending: day }, production_ids: [w.production_a.id],
      theater_id: w.theater_a.id, starting_date: day, ending_date: day, starting_date_donor: day,
      ending_date_donor: day }
  end

  row :index, :get, '/admin/reports', anonymous: :login, producers: :ok, staff: :ok
  row :index, :get, '/admin/reports/order_dump',
      variant: 'report address', anonymous: :login, producers: :ok, staff: :ok

  row :trg_dump, :post, '/admin/reports/trg_dump', params: query, **staff_only

  # Reports for every login, on the user's own productions and theaters.
  row :production_sales_by_performance, :post, '/admin/reports/production_sales_by_performance',
      params: query, anonymous: :login, producers: :ok, staff: :ok
  row :royalty_report, :post, '/admin/reports/royalty_report',
      params: query, anonymous: :login, producer_own: :ok, producer_other: :denied, staff: :ok
  row :order_dump, :post, '/admin/reports/order_dump', params: query, anonymous: :login, producers: :ok, staff: :ok
  # Donations credited to theater A.
  row :donation_dump, :post, '/admin/reports/donation_dump',
      params: query, anonymous: :login, producer_own: :ok, producer_other: :denied, staff: :ok

  # House reports.
  row :attended_dump, :post, '/admin/reports/attended_dump', params: query, **staff_only
  row :first_time_attendees, :post, '/admin/reports/first_time_attendees', params: query, **staff_only
  row :daily_box_office_receipts, :post, '/admin/reports/daily_box_office_receipts',
      params: query, anonymous: :login, producers: :denied
  row :donations_total, :post, '/admin/reports/donations_total', params: query, anonymous: :login, producers: :denied
  row :weekly_box_office, :post, '/admin/reports/weekly_box_office', params: query, **staff_only
  row :flexpass_sales, :post, '/admin/reports/flexpass_sales', params: query, **staff_only
  row :flex_pass_patron_report, :post, '/admin/reports/flex_pass_patron_report', params: query, **staff_only
  row :fulfill_tickets, :post, '/admin/reports/fulfill_tickets', params: query, anonymous: :login, producers: :denied
  row :ticket_printer_status, :get, '/admin/reports/ticket_printer_status', **staff_only
  row :house_management_seating, :post, '/admin/reports/house_management_seating',
      params: query, anonymous: :login, producers: :denied
  row :resource_pull, :post, '/admin/reports/resource_pull', params: query, **staff_only
  row :membership_usage, :post, '/admin/reports/membership_usage', params: query, **staff_only
  row :membership_export, :post, '/admin/reports/membership_export', params: query, **staff_only
  row :mine_customer_data, :post, '/admin/reports/mine_customer_data',
      params: query, anonymous: :login, producers: :denied, box_office: :denied
  %i[daily_box_office_receipts donations_total fulfill_tickets house_management_seating].each do |action|
    unasserted action, :staff
  end
  unasserted :mine_customer_data, :administrator

  # Scaffold actions nothing links to.
  row :new, :get, '/admin/reports/new', anonymous: :login, producers: :denied, staff: :denied
  row :edit, :get, "/admin/reports/#{missing}/edit", anonymous: :login, producers: :denied, staff: :denied
  row :create, :post, '/admin/reports', anonymous: :login, producers: :denied, staff: :denied
  row :update, :patch, "/admin/reports/#{missing}", anonymous: :login, producers: :denied, staff: :denied
  row :destroy, :delete, "/admin/reports/#{missing}", anonymous: :login, producers: :denied, staff: :denied
end

AuthorizationMatrix.requests 'admin/analysis' do
  row :index, :get, '/admin/analysis', anonymous: :login, producers: :ok, box_office: :denied, administrator: :ok
  row :rate_of_sales, :get, '/admin/analysis/rate_of_sales',
      anonymous: :login, producers: :ok, box_office: :denied, administrator: :ok
  row :ticket_revenue, :get, '/admin/analysis/ticket_revenue',
      anonymous: :login, producers: :ok, box_office: :denied, administrator: :ok
  row :audience, :get, '/admin/analysis/audience',
      anonymous: :login, producers: :ok, box_office: :denied, administrator: :ok
  row :advance_sales, :get, '/admin/analysis/advance_sales',
      anonymous: :login, producers: :ok, box_office: :denied, administrator: :ok
  row :memberships, :get, '/admin/analysis/memberships', **admin_only
  # The attendees of production A, compared with theater A.
  row :audience_export, :post, '/admin/analysis/audience_export',
      params: lambda { |w|
        { target_production_id: w.production_a.id, comparison_theater_ids: [w.theater_a.id], segment_key: 'cohort' }
      },
      anonymous: :login, producer_own: :ok, producer_other: :denied, box_office: :denied, administrator: :ok
end
