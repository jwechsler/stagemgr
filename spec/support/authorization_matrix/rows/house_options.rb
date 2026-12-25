AuthorizationMatrix.requests 'admin/system_options' do
  row :index, :get, '/admin/system_options', **staff_only
end

AuthorizationMatrix.requests 'admin/payment_types' do
  payment_type = ->(_w) { FactoryBot.create(:external_payment_type) }
  member = ->(suffix) { ->(w) { "/admin/payment_types/#{payment_type.call(w).id}#{suffix}" } }
  body = { payment_type: { display_name: 'Matrix Voucher' } }

  row :index, :get, '/admin/payment_types', **staff_only
  row :new, :get, '/admin/payment_types/new', anonymous: :login, producers: :denied, box_office: :denied
  unasserted :new, :administrator
  row :new_external_payment, :get, '/admin/payment_types/new_external_payment', **admin_only
  row :create_external_payment, :post, '/admin/payment_types/create_external_payment', params: body, **admin_only
  row :edit, :get, member.call('/edit'), **admin_only
  row :update, :patch, member.call(''), params: body, **admin_only
  row :destroy, :delete, member.call(''), **admin_only
end

AuthorizationMatrix.requests 'admin/special_features' do
  feature = ->(_w) { SpecialFeature.create!(short_name: 'Matrix Feature', description: 'A feature.') }
  resource_rows '/admin/special_features', record: feature, key: :special_feature,
                                           attributes: { short_name: 'Matrix Other', description: 'Another.' },
                                           cells: staff_only
end

AuthorizationMatrix.requests 'admin/special_offers' do
  offer = ->(_w) { FactoryBot.create(:percent_off_special_offer) }
  resource_rows '/admin/special_offers', record: offer, key: :percent_off_special_offer,
                                         attributes: { code: 'MATRIXOFF', amount: 10 },
                                         except: [:destroy], cells: staff_only,
                                         overrides: { show: { anonymous: :login, producers: :denied } }
  row :duplicate, :post, ->(w) { "/admin/special_offers/#{offer.call(w).id}/duplicate" },
      params: { percent_off_special_offer: { code: 'MATRIXDUP' } }, **staff_only
  unasserted :show, :staff
end

AuthorizationMatrix.requests 'admin/service_item_templates' do
  template = ->(_w) { FactoryBot.create(:service_item_template) }
  resource_rows '/admin/service_item_templates', record: template, key: :service_item_template,
                                                 only: %i[index show], cells: staff_only
  resource_rows '/admin/service_item_templates', record: template, key: :service_item_template,
                                                 attributes: { name: 'Matrix Fee' }, only: %i[new create edit update],
                                                 cells: staff_only,
                                                 overrides: { update: { anonymous: :login, producers: :denied } }
  unasserted :update, :staff
end

AuthorizationMatrix.requests 'admin/default_ticket_classes' do
  ticket_class = ->(_w) { FactoryBot.create(:default_ticket_class) }
  resource_rows '/admin/default_ticket_classes', record: ticket_class, key: :default_ticket_class,
                                                 attributes: { class_name: 'Matrix Class' }, cells: admin_only
end

AuthorizationMatrix.requests 'admin/resourced_ticket_classes' do
  ticket_class = ->(_w) { FactoryBot.create(:resourced_ticket_class) }
  resource_rows '/admin/resourced_ticket_classes', record: ticket_class, key: :resourced_ticket_class,
                                                   attributes: { class_name: 'Matrix Class' }, cells: admin_only
  row :sync_status, :get, ->(w) { "/admin/resourced_ticket_classes/#{ticket_class.call(w).id}/sync_status" },
      **admin_only
end

AuthorizationMatrix.requests 'admin/markdown_previews' do
  row :create, :post, '/admin/markdown_preview', params: { text: '*hello*', flavor: 'web' }, **staff_only
end

AuthorizationMatrix.requests 'admin/lgl_sync' do
  row :index, :get, '/admin/lgl_sync', **admin_only
  %i[poll sweep backfill donor_levels gift_history campaign].each do |action|
    row action, :post, "/admin/lgl_sync/#{action}", **admin_only
  end
end

AuthorizationMatrix.requests 'admin/sample_emails' do
  row :create, :post, '/admin/sample_emails',
      params: ->(w) { { kind: 'production_confirmation', production_id: w.production_a.id } }, **staff_only
end
