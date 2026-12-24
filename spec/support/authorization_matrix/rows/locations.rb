location = ->(_w) { FactoryBot.create(:location) }

AuthorizationMatrix.requests 'admin/locations' do
  resource_rows '/admin/locations', record: location, key: :location, attributes: { name: 'Matrix Building' },
                                    except: [:destroy], cells: admin_only,
                                    overrides: { index: staff_only, show: staff_only }
  row :email_preview, :get, ->(w) { "/admin/locations/#{location.call(w).id}/email_preview" },
      params: { kind: 'confirmation' }, **staff_only
end

AuthorizationMatrix.requests 'admin/visit_blocks' do
  block = ->(w) { FactoryBot.create(:visit_block, location: location.call(w)) }
  base = ->(w) { "/admin/locations/#{location.call(w).id}/visit_blocks" }
  member = ->(suffix) { ->(w) { block.call(w).then { |b| "/admin/locations/#{b.location_id}/visit_blocks/#{b.id}#{suffix}" } } }
  body = { visit_block: { title: 'Matrix Parking', body: 'Street parking.' } }

  row :new, :get, ->(w) { "#{base.call(w)}/new" }, **staff_only
  row :create, :post, base, params: body, **staff_only
  row :edit, :get, member.call('/edit'), **staff_only
  row :update, :patch, member.call(''), params: body, **staff_only
  row :destroy, :delete, member.call(''), **staff_only
  row :move_up, :patch, member.call('/move_up'), **staff_only
  row :move_down, :patch, member.call('/move_down'), **staff_only
end

AuthorizationMatrix.requests 'admin/scanner_devices' do
  device = ->(_w) { FactoryBot.create(:scanner_device) }
  member = ->(suffix) { ->(w) { "/admin/scanner_devices/#{device.call(w).id}#{suffix}" } }

  resource_rows '/admin/scanner_devices', record: device, key: :scanner_device,
                                          attributes: { name: 'Matrix Scanner' }, except: [:destroy],
                                          cells: staff_only
  row :pair, :post, member.call('/pair'), **staff_only
  row :revoke, :post, member.call('/revoke'), **staff_only
end
