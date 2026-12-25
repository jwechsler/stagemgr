require 'rails_helper'
require Rails.root.join('spec/support/request_login')

# Where an attached file can be fetched from, address by address.
#
# A stored file (FileStore: a generated report, an import, an import's
# results) is fetched at /admin/file_stores/:id/download by the user it
# belongs to; spec/requests/admin/file_stores_spec.rb covers that action.
# Every address Active Storage itself routes answers "not found" for a stored
# file and goes on serving the public images (production images, theater
# logos). Files are attached in the form post of the page they are chosen on.
RSpec.describe 'Addresses of attached files', type: :request do
  include RequestLogin

  let(:png) do
    Base64.decode64('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg==')
  end
  let(:csv) { "Name,Email\n\"Patron, Pat\",pat@example.com\n" }

  let(:production) { FactoryBot.create(:production) }
  let(:theater) { production.theater }
  let(:owner) { FactoryBot.create(:user, :producer, theaters: [theater]) }
  let(:colleague) { FactoryBot.create(:user, :producer, theaters: [theater]) }
  let(:other_company_user) do
    FactoryBot.create(:user, :producer, theaters: [FactoryBot.create(:theater, name: 'Another Company')])
  end
  let(:box_office) { FactoryBot.create(:user, :box_office) }
  let(:administrator) { FactoryBot.create(:admin_user) }
  let(:everyone_else) do
    { 'a colleague at the same theater' => colleague, "another company's user" => other_company_user,
      'a box office user' => box_office, 'an administrator' => administrator }
  end
  let(:all_callers) { { 'a visitor' => nil, 'the owner' => owner }.merge(everyone_else) }

  before do
    production # creating a production queues jobs of its own
    allow(Resque).to receive(:enqueue)
  end

  def stored_file_for(user, body:, filename:, content_type:, worker: FileStore::REPORT)
    FileStore.create!(user: user, worker: worker, notes: 'Attendees').tap do |file|
      file.datafile.attach(io: StringIO.new(body), filename: filename, content_type: content_type)
    end
  end

  def upload(body, filename, content_type)
    Rack::Test::UploadedFile.new(StringIO.new(body), content_type, original_filename: filename)
  end

  # Current attributes are cleared by every request, so the host is set again
  # for each address that is built outside a request.
  def with_host
    ActiveStorage::Current.url_options = { host: 'www.example.com' }
    yield
  end

  def disk_addresses_for(blob)
    with_host do
      [blob.url(expires_in: 5.minutes, disposition: :attachment), blob.url(expires_in: 5.minutes, disposition: :inline)]
    end
  end

  # Every GET address Active Storage routes for a blob, by route name and by
  # the unnamed short forms.
  def blob_addresses_for(attached)
    blob = attached.blob
    [rails_service_blob_path(blob.signed_id, blob.filename),
     rails_service_blob_proxy_path(blob.signed_id, blob.filename),
     "/rails/active_storage/blobs/#{blob.signed_id}/#{ERB::Util.url_encode(blob.filename.to_s)}",
     rails_blob_path(attached),
     rails_blob_path(attached, disposition: 'attachment'),
     rails_storage_redirect_path(attached),
     rails_storage_proxy_path(attached),
     url_for(attached)]
  end

  def representation_addresses_for(attached, transformations = { resize_to_limit: [10, 10] })
    blob = attached.blob
    variation = ActiveStorage::Variation.wrap(transformations).key
    [rails_blob_representation_path(blob.signed_id, variation, blob.filename),
     rails_blob_representation_proxy_path(blob.signed_id, variation, blob.filename),
     "/rails/active_storage/representations/#{blob.signed_id}/#{variation}/#{ERB::Util.url_encode(blob.filename.to_s)}"]
  end

  def as_each(callers)
    callers.each do |who, user|
      reset!
      log_in(user) if user
      yield who
    end
  end

  describe 'the addresses Active Storage routes' do
    it 'are the nine this spec covers' do
      routed = Rails.application.routes.routes
                    .select { |route| route.defaults[:controller].to_s.start_with?('active_storage/') }
                    .map { |route| "#{route.verb} #{route.defaults[:controller]}##{route.defaults[:action]}" }

      expect(routed.tally).to eq(
        'GET active_storage/blobs/redirect#show' => 2,
        'GET active_storage/blobs/proxy#show' => 1,
        'GET active_storage/representations/redirect#show' => 2,
        'GET active_storage/representations/proxy#show' => 1,
        'GET active_storage/disk#show' => 1,
        'PUT active_storage/disk#update' => 1,
        'POST active_storage/direct_uploads#create' => 1
      )
    end
  end

  describe 'a stored file' do
    let(:report) { stored_file_for(owner, body: csv, filename: 'attendees report.csv', content_type: 'text/csv') }
    let(:chart) { stored_file_for(owner, body: png, filename: 'chart.png', content_type: 'image/png') }

    it 'is not found at any blob address, whoever asks' do
      addresses = blob_addresses_for(report.datafile)

      as_each(all_callers) do |who|
        addresses.each do |address|
          get address

          expect(response).to have_http_status(:not_found), "#{address} as #{who}"
          expect(response.body).to be_empty
          expect(response.headers['Location']).to be_nil
        end
      end
    end

    it 'is not found at any representation address, and no image is made from it' do
      addresses = representation_addresses_for(chart.datafile) + representation_addresses_for(report.datafile)

      as_each(all_callers) do |who|
        addresses.each do |address|
          expect { get address }.not_to change(ActiveStorage::Blob, :count)
          expect(response).to have_http_status(:not_found), "#{address} as #{who}"
          expect(response.body).to be_empty
        end
      end
      expect(ActiveStorage::VariantRecord.count).to eq(0)
    end

    it 'is not found at its disk service address, whoever asks' do
      addresses = disk_addresses_for(report.datafile.blob) + disk_addresses_for(chart.datafile.blob)

      as_each(all_callers) do |who|
        addresses.each do |address|
          get address

          expect(response).to have_http_status(:not_found), "#{address} as #{who}"
          expect(response.body).to be_empty
        end
      end
    end

    it 'is not found by a HEAD request or a request for part of the file either' do
      blob = report.datafile.blob
      head rails_service_blob_proxy_path(blob.signed_id, blob.filename)
      expect(response).to have_http_status(:not_found)

      get rails_service_blob_proxy_path(blob.signed_id, blob.filename), headers: { 'Range' => 'bytes=0-9' }
      expect(response).to have_http_status(:not_found)
      expect(response.body).to be_empty

      get disk_addresses_for(blob).first, headers: { 'Range' => 'bytes=0-9' }
      expect(response).to have_http_status(:not_found)
      expect(response.body).to be_empty
    end

    it 'is not found at the disk address of an image already made from it' do
      variant = chart.datafile.variant(resize_to_limit: [10, 10]).processed

      disk_addresses_for(variant.image.blob).each do |address|
        get address
        expect(response).to have_http_status(:not_found), address
      end
      (blob_addresses_for(variant.image) + representation_addresses_for(chart.datafile)).each do |address|
        get address
        expect(response).to have_http_status(:not_found), address
      end
    end

    it 'is not found at any address when another record shares its blob' do
      shared = ActiveStorage::Blob.create_and_upload!(io: StringIO.new(png), filename: 'shared.png',
                                                      content_type: 'image/png')
      production.promo.attach(shared)
      FileStore.create!(user: owner, worker: FileStore::IMPORT).datafile.attach(shared)

      (blob_addresses_for(production.promo) + disk_addresses_for(shared)).each do |address|
        get address
        expect(response).to have_http_status(:not_found), address
      end
    end

    it 'is still read on the server by the code that mails and imports it' do
      expect(report.datafile.download).to eq(csv)
      expect(File.read(report.path)).to eq(csv)
    end
  end

  describe 'a stored file whose record is removed' do
    let(:report) { stored_file_for(owner, body: csv, filename: 'attendees.csv', content_type: 'text/csv') }
    let(:chart) { stored_file_for(owner, body: png, filename: 'chart.png', content_type: 'image/png') }

    # Nothing here is left to the job that removes blobs later.
    before { allow(ActiveStorage::PurgeJob).to receive(:perform_later) }

    # A blob that no longer exists is "record not found", which production
    # answers with 404 and the test environment raises.
    def expect_not_found_at(addresses)
      addresses.each do |address|
        begin
          get address
        rescue ActiveRecord::RecordNotFound
          next
        end
        expect(response).to have_http_status(:not_found), address
        expect(response.body).to be_empty
      end
    end

    it 'leaves storage with the record when old files are aged out, without waiting for a job' do
      blob = report.datafile.blob
      addresses = blob_addresses_for(report.datafile) + disk_addresses_for(blob)
      service = blob.service
      report.update_columns(created_at: 25.hours.ago)
      recent = stored_file_for(owner, body: csv, filename: 'recent.csv', content_type: 'text/csv')

      expect { AgeOutFileStore.perform(FileStore::REPORT, 24) }
        .to change(FileStore, :count).by(-1).and change(ActiveStorage::Blob, :count).by(-1)

      expect(service.exist?(blob.key)).to be(false)
      expect(ActiveStorage::Blob.where(id: blob.id)).to be_empty
      expect(recent.reload.datafile.download).to eq(csv)
      expect_not_found_at(addresses)
    end

    it 'takes the images made from it out of storage as well' do
      variant = chart.datafile.variant(resize_to_limit: [10, 10]).processed
      blobs = [chart.datafile.blob, variant.image.blob]
      addresses = blobs.flat_map { |blob| disk_addresses_for(blob) }
      service = blobs.first.service

      chart.destroy

      blobs.each { |blob| expect(service.exist?(blob.key)).to be(false) }
      expect(ActiveStorage::Blob.where(id: blobs.map(&:id))).to be_empty
      expect(ActiveStorage::VariantRecord.count).to eq(0)
      expect_not_found_at(addresses)
    end

    it 'takes its data out of storage even when another record shares the blob' do
      shared = ActiveStorage::Blob.create_and_upload!(io: StringIO.new(png), filename: 'shared.png',
                                                      content_type: 'image/png')
      production.promo.attach(shared)
      file = FileStore.create!(user: owner, worker: FileStore::IMPORT)
      file.datafile.attach(shared)
      addresses = blob_addresses_for(production.promo) + disk_addresses_for(shared)

      file.destroy

      expect(shared.service.exist?(shared.key)).to be(false)
      addresses.each do |address|
        begin
          get address
          get response.location if response.redirect?
        rescue ActiveStorage::FileNotFoundError
          next
        end
        expect(response.body.b).not_to eq(png.b), address
        expect(response).to have_http_status(:not_found), address unless address.include?('/proxy/')
      end
    end

    it 'is not found while its blob is attached to nothing' do
      blob = report.datafile.blob
      addresses = blob_addresses_for(report.datafile) + disk_addresses_for(blob)
      ActiveStorage::Attachment.where(blob_id: blob.id).delete_all

      as_each('a visitor' => nil, 'the owner' => owner) { expect_not_found_at(addresses) }
    end
  end

  describe 'a public image' do
    before do
      production.promo.attach(io: StringIO.new(png), filename: 'promo.png', content_type: 'image/png')
      theater.logo.attach(io: StringIO.new(png), filename: 'logo.png', content_type: 'image/png')
      # Stored files exist alongside the images.
      stored_file_for(owner, body: csv, filename: 'attendees.csv', content_type: 'text/csv')
      stored_file_for(owner, body: png, filename: 'chart.png', content_type: 'image/png')
    end

    def expect_image_served(address, body: nil)
      get address
      if response.redirect?
        expect(URI(response.location).path).to start_with('/rails/active_storage/disk/')
        get response.location
      end
      expect(response).to have_http_status(:ok), address
      expect(response.media_type).to eq('image/png')
      expect(response.body.b).to eq(body.b) if body
    end

    it 'is served to a visitor at every blob address' do
      { 'production image' => production.promo, 'theater logo' => theater.logo }.each_value do |image|
        blob_addresses_for(image).each { |address| expect_image_served(address, body: png) }
      end
    end

    it 'is served to a visitor at its disk service address' do
      [production.promo, theater.logo].each do |image|
        disk_addresses_for(image.blob).each { |address| expect_image_served(address, body: png) }
      end
    end

    it 'is served to a visitor resized, by redirect and by proxy' do
      [production.promo, theater.logo].each do |image|
        representation_addresses_for(image).each { |address| expect_image_served(address) }
        expect_image_served(url_for(image.variant(resize_to_limit: [5, 5])))
      end
      expect(ActiveStorage::VariantRecord.count).to be >= 2
    end

    it 'is served to a visitor at the disk address of its resized copy' do
      [production.promo, theater.logo].each do |image|
        variant = image.variant(resize_to_limit: [10, 10]).processed

        disk_addresses_for(variant.image.blob).each { |address| expect_image_served(address) }
      end
    end

    it 'is served the same to a logged-in user' do
      log_in(box_office)

      blob_addresses_for(production.promo).each { |address| expect_image_served(address, body: png) }
    end

    it 'is not found at an address whose signature does not verify' do
      blob = production.promo.blob

      get rails_service_blob_path("#{blob.signed_id}x", blob.filename)
      expect(response).to have_http_status(:not_found)
      get "/rails/active_storage/disk/#{blob.signed_id}/#{blob.filename}"
      expect(response).to have_http_status(:not_found)
    end
  end

  describe 'an upload from the browser straight to storage' do
    let(:blob_params) do
      { blob: { filename: 'list.csv', byte_size: csv.bytesize, checksum: Digest::MD5.base64digest(csv),
                content_type: 'text/csv' } }
    end

    it 'is refused for a visitor and for every kind of user, as JSON or as a form post' do
      as_each(all_callers) do |who|
        [{ as: :json }, {}].each do |encoding|
          expect { post rails_direct_uploads_path, params: blob_params, **encoding }
            .not_to change(ActiveStorage::Blob, :count)
          expect(response).to have_http_status(:not_found), "as #{who}"
          expect(response.body).to be_empty
        end
      end
    end

    it 'is refused the same way when request forgery protection is on' do
      allow_any_instance_of(ActionController::Base).to receive(:protect_against_forgery?).and_return(true)
      log_in(box_office)

      expect { post rails_direct_uploads_path, params: blob_params, as: :json }
        .not_to change(ActiveStorage::Blob, :count)
      expect(response).to have_http_status(:not_found)
    end

    it 'has no storage address that accepts the file' do
      pending_blob = ActiveStorage::Blob.create_before_direct_upload!(**blob_params[:blob])
      address = with_host { pending_blob.service_url_for_direct_upload }

      as_each('a visitor' => nil, 'a box office user' => box_office) do |who|
        put address, params: csv, headers: { 'Content-Type' => 'text/csv' }

        expect(response).to have_http_status(:not_found), "as #{who}"
      end
      expect(pending_blob.service.exist?(pending_blob.key)).to be(false)
    end
  end

  describe 'a file chosen on a form' do
    def stored_by(user)
      FileStore.where(user: user).order(:id).last
    end

    it 'is stored by each import on the imports page from an ordinary multipart post' do
      log_in(box_office)
      common = { production: { production_id: production.id }, theater: { theater_id: theater.id },
                 payment_type: { payment_type_id: '1' } }

      { 'imports' => TrgImport, 'imports/mailing_cards' => MailingCardImport,
        'imports/external_contacts' => ExternalAddressesImport, 'imports/bulk_orders' => BulkOrderImport,
        'imports/bulk_flex_pass_orders' => BulkFlexOrderImport,
        'imports/donation_levels' => LglDonorImport }.each do |path, job|
        filename = "#{path.tr('/', '-')}.csv"

        expect do
          post "/admin/#{path}", params: common.merge(file_store: { datafile: upload(csv, filename, 'text/csv') })
        end.to change(FileStore, :count).by(1), path

        stored = stored_by(box_office)
        expect(stored.worker).to eq(FileStore::IMPORT)
        expect(stored.file_name).to eq(filename)
        expect(stored.datafile.content_type).to eq('text/csv')
        expect(stored.datafile.download).to eq(csv)
        expect(File.read(stored.path)).to eq(csv)
        expect(Resque).to have_received(:enqueue).with(job, stored.id, any_args)
      end
    end

    it 'lists an import for the user who posted it, with a link only that user can follow' do
      log_in(box_office)
      post '/admin/imports', params: { file_store: { datafile: upload(csv, 'attendees.csv', 'text/csv') },
                                       production: { production_id: production.id } }
      stored = stored_by(box_office)

      get '/admin/imports'
      expect(response.body).to include("/admin/file_stores/#{stored.id}/download")
      expect(response.body).not_to include('/rails/active_storage/')
      get "/admin/file_stores/#{stored.id}/download"
      expect(response.body).to eq(csv)

      reset!
      log_in(administrator)
      get '/admin/imports'
      expect(response.body).not_to include("/admin/file_stores/#{stored.id}/download")
      get "/admin/file_stores/#{stored.id}/download"
      expect(response).to have_http_status(:not_found)
    end

    it 'asks for a file when an import is posted without one' do
      log_in(box_office)

      expect { post '/admin/imports', params: { production: { production_id: production.id } } }
        .not_to change(FileStore, :count)
      expect(response).to redirect_to('/admin/imports')
      expect(flash[:error]).to eq('You must choose a file to import')
    end

    it 'is taken by an import from the form post only: the name of a file already in storage is not a file' do
      promo = production.promo.attach(io: StringIO.new(png), filename: 'promo.png', content_type: 'image/png') &&
              production.promo
      report = stored_file_for(owner, body: csv, filename: 'attendees.csv', content_type: 'text/csv')
      log_in(box_office)

      [promo.blob, report.datafile.blob].each do |blob|
        %w[imports imports/mailing_cards imports/external_contacts imports/bulk_orders
           imports/bulk_flex_pass_orders imports/donation_levels].each do |path|
          expect do
            post "/admin/#{path}", params: { file_store: { datafile: blob.signed_id },
                                             production: { production_id: production.id },
                                             theater: { theater_id: theater.id },
                                             payment_type: { payment_type_id: '1' } }
          end.not_to change(ActiveStorage::Attachment, :count), path
          expect(flash[:error]).to eq('You must choose a file to import')
        end
      end
      expect(FileStore.where(user: box_office)).to be_empty
      expect(Resque).not_to have_received(:enqueue)

      reset!
      get rails_blob_path(promo)
      expect(response).to have_http_status(:redirect)
    end

    it 'is a file: text naming a file already in storage attaches nothing, on any form' do
      festival = FactoryBot.create(:festival)
      patron = FactoryBot.create(:address)
      seat_map = FactoryBot.create(:seat_map)
      report = stored_file_for(owner, body: png, filename: 'chart.png', content_type: 'image/png')
      production.promo.attach(io: StringIO.new(png), filename: 'promo.png', content_type: 'image/png')
      log_in(administrator)

      [report.datafile.blob, production.promo.blob].each do |blob|
        text = blob.signed_id
        { "/admin/theaters/#{theater.id}/productions/#{production.id}" => { production: { promo: text } },
          "/admin/festivals/#{festival.id}" => { festival: { box_office_image: text } },
          "/admin/addresses/#{patron.id}" => { address: { photo: text } },
          "/admin/theaters/#{theater.id}" => { theater: { logo: text } },
          "/admin/venues/#{seat_map.venue_id}/seat_maps/#{seat_map.id}" => { seat_map: { base_image_map: text } } }.each do |path, params|
          expect { patch path, params: params }.not_to change(ActiveStorage::Attachment, :count), path
        end
      end
      expect(ActiveStorage::Attachment.where(blob_id: report.datafile.blob.id).pluck(:record_type)).to eq(['FileStore'])
      expect(festival.reload.box_office_image).not_to be_attached
      expect(patron.reload.photo).not_to be_attached
    end

    it 'is a file for every attachment the application has' do
      text = stored_file_for(owner, body: png, filename: 'chart.png', content_type: 'image/png').datafile.blob.signed_id
      attachments = [Address, Production, Festival, Theater, SeatMap, MembershipOffer, FileStore]
                    .flat_map { |model| model.attachment_reflections.keys.map { |name| [model, name] } }

      expect(attachments.size).to eq(10)
      attachments.each do |model, name|
        expect { model.new.public_send("#{name}=", text) }
          .to raise_error(ActiveSupport::MessageVerifier::InvalidSignature), "#{model}##{name}"
      end
    end

    it 'is attached to a production and a festival, and the public images stay public' do
      festival = FactoryBot.create(:festival)
      log_in(administrator)

      patch "/admin/theaters/#{theater.id}/productions/#{production.id}",
            params: { production: { promo: upload(png, 'promo.png', 'image/png') } }
      patch "/admin/festivals/#{festival.id}",
            params: { festival: { box_office_image: upload(png, 'festival.png', 'image/png') } }

      expect(production.reload.promo.filename.to_s).to eq('promo.png')
      expect(production.promo.content_type).to eq('image/png')
      expect(festival.reload.box_office_image.filename.to_s).to eq('festival.png')
      expect(festival.box_office_image.download.b).to eq(png.b)

      reset!
      [production.promo, festival.box_office_image].each do |image|
        get rails_blob_path(image)
        expect(response).to have_http_status(:redirect)
        get response.location
        expect(response).to have_http_status(:ok)
      end
    end

    it 'is attached to a patron as a photo, stored at card size as a JPEG' do
      patron = FactoryBot.create(:address)
      large_photo = Vips::Image.black(1500, 2000).add(128).cast(:uchar).write_to_buffer('.png')
      log_in(box_office)

      patch "/admin/addresses/#{patron.id}",
            params: { address: { photo: upload(large_photo, 'patron.png', 'image/png') } }

      expect(response).to redirect_to("/admin/addresses/#{patron.id}")
      photo = patron.reload.photo
      expect(photo).to be_attached
      expect(photo.blob.service.exist?(photo.key)).to be(true)
      expect(photo.blob.metadata['capped']).to be(true)
      expect(photo.content_type).to eq('image/jpeg')
      expect(photo.filename.to_s).to eq('patron.jpg')
      stored = Vips::Image.new_from_buffer(photo.download, '')
      expect([stored.width, stored.height]).to eq(Address::PHOTO_STORED)

      get "/admin/addresses/#{patron.id}"
      expect(response).to have_http_status(:ok)
      get "/admin/addresses/#{patron.id}/edit"
      expect(response).to have_http_status(:ok)
      thumb = Nokogiri::HTML(response.body).at_css('img.address-photo-thumb')['src']
      reset!
      get thumb
      get response.location if response.redirect?
      expect(response).to have_http_status(:ok)
      expect(response.media_type).to start_with('image/')
    end
  end

  describe 'the pages' do
    it 'post every file field with its own form' do
      festival = FactoryBot.create(:festival)
      patron = FactoryBot.create(:address)
      log_in(administrator)

      { '/admin/imports' => 6, "/admin/theaters/#{theater.id}/productions/#{production.id}/edit" => 1,
        "/admin/festivals/#{festival.id}/edit" => 1, "/admin/addresses/#{patron.id}/edit" => 1 }.each do |page, count|
        get page
        expect(response).to have_http_status(:ok), page
        inputs = Nokogiri::HTML(response.body).css('input[type=file]')
        expect(inputs.size).to eq(count), page
        inputs.each do |input|
          expect(input['data-direct-upload-url']).to be_nil
          expect(input.ancestors('form').first['enctype']).to eq('multipart/form-data')
        end
        expect(response.body).not_to include('direct_upload')
      end
    end

    it 'do not load the script that uploads from the browser to storage' do
      manifest = Rails.root.join('app/assets/javascripts/application.js').read

      expect(manifest).not_to match(%r{^\s*//=\s*require\s+activestorage})
      views = Rails.root.glob('app/views/**/*.{haml,erb}').select { |view| view.read.match?(/direct_upload/) }
      expect(views).to eq([])
    end
  end
end
