AuthorizationMatrix.requests 'admin/file_stores' do
  download = ->(key) { ->(w) { "/admin/file_stores/#{w[key].id}/download" } }
  producers_file = "a Producer's file"

  row :download, :get, download.call(:stored_file_producer_own),
      variant: producers_file, anonymous: :login, producer_own: :ok, producer_other: :not_found, staff: :not_found
  row :download, :get, download.call(:stored_file_box_office),
      variant: "a box office user's file", anonymous: :login, producers: :not_found, box_office: :ok,
      administrator: :not_found
  missing_id :download, "/admin/file_stores/#{missing}/download",
             variant: producers_file, personas: %i[producer_other box_office administrator]
end
