AuthorizationMatrix.requests 'admin/imports' do
  upload = lambda do |w|
    file = Rack::Test::UploadedFile.new(StringIO.new("a,b\n1,2\n"), 'text/csv', original_filename: 'import.csv')
    { file_store: { datafile: file }, production: { production_id: w.production_a.id },
      theater: { theater_id: w.theater_a.id }, payment_type: { payment_type_id: '1' } }
  end
  unchanged = ->(_w) { FileStore.count }

  row :index, :get, '/admin/imports', **staff_only
  row :create, :post, '/admin/imports', params: upload, unchanged: unchanged, **staff_only
  %i[mailing_cards external_contacts bulk_orders bulk_flex_pass_orders donation_levels].each do |action|
    row action, :post, "/admin/imports/#{action}", params: upload, unchanged: unchanged, **staff_only
  end
end
