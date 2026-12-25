require 'rails_helper'
require Rails.root.join('spec/support/request_login')

# A stored file (a generated report, an import, an import's results) is
# downloaded by the user it belongs to, through Admin::FileStoresController.
# What Active Storage's own addresses answer, and how the forms attach a
# file, is in spec/requests/stored_file_addresses_spec.rb.
RSpec.describe 'Stored files', type: :request do
  include RequestLogin

  let(:png) do
    Base64.decode64('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg==')
  end
  let(:csv) { "name,email\nPat Patron,pat@example.com\n" }

  let(:owner) { FactoryBot.create(:user, :producer, theaters: [production.theater]) }
  let(:colleague) { FactoryBot.create(:user, :producer, theaters: [production.theater]) }
  let(:other_producer) { FactoryBot.create(:user, :producer, theaters: [FactoryBot.create(:theater, name: 'Another Company')]) }
  let(:box_office) { FactoryBot.create(:user, :box_office) }
  let(:administrator) { FactoryBot.create(:admin_user) }
  let(:production) { FactoryBot.create(:production) }
  let(:stored_file) { stored_file_for(owner) }

  before do
    production # creating a production queues jobs of its own
    allow(Resque).to receive(:enqueue)
  end

  def stored_file_for(user, body: "name,email\nPat Patron,pat@example.com\n", filename: 'attendees.csv', content_type: 'text/csv')
    FileStore.create!(user: user, worker: FileStore::REPORT, notes: 'Attendees').tap do |file|
      file.datafile.attach(io: StringIO.new(body), filename: filename, content_type: content_type)
    end
  end

  def download_path(file)
    "/admin/file_stores/#{file.id}/download"
  end

  describe 'GET /admin/file_stores/:id/download' do
    it 'sends the file to the user it belongs to, as a download that is not cached' do
      log_in(owner)
      get download_path(stored_file)

      expect(response).to have_http_status(:ok)
      expect(response.body).to eq(csv)
      expect(response.media_type).to eq('text/csv')
      expect(response.headers['Content-Disposition']).to start_with('attachment; filename="attendees.csv"')
      expect(response.headers['Cache-Control']).to eq('no-store')
    end

    it 'serves a file a browser could display as a download all the same' do
      page = stored_file_for(owner, body: '<p>report</p>', filename: 'report.html', content_type: 'text/html')
      log_in(owner)
      get download_path(page)

      expect(response.headers['Content-Disposition']).to start_with('attachment;')
      expect(response.media_type).to eq('application/octet-stream')
    end

    it 'keeps the name and type of each kind of file the application stores' do
      log_in(owner)
      { ['tickets.pdf', 'application/pdf'] => "%PDF-1.4\n%\xE2\xE3\n".b,
        ['results.xlsx', 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet'] => "PK\x03\x04\x00\xFF".b,
        ['chart.png', 'image/png'] => png,
        ['Liste d’été.csv', 'text/csv'] => csv }.each do |(filename, content_type), body|
        file = stored_file_for(owner, body: body, filename: filename, content_type: content_type)
        get "/admin/file_stores/#{file.id}/download"

        expect(response).to have_http_status(:ok), filename
        expect(response.body.b).to eq(body.b), filename
        expect(response.media_type).to eq(content_type)
        disposition = response.headers['Content-Disposition']
        expect(disposition).to start_with('attachment;')
        expect(disposition).to include("filename*=UTF-8''#{ERB::Util.url_encode(filename)}")
      end
    end

    it 'is sent to its owner whether it is a report or an import' do
      import = stored_file_for(box_office, body: csv, filename: 'list.csv', content_type: 'text/csv')
      import.update!(worker: FileStore::IMPORT)
      log_in(box_office)
      get "/admin/file_stores/#{import.id}/download"

      expect(response).to have_http_status(:ok)
      expect(response.body).to eq(csv)
    end

    it "answers not found for another user's file, whatever that user's role, and sends nothing of the file" do
      [colleague, other_producer, box_office, administrator].each do |user|
        reset!
        log_in(user)
        get download_path(stored_file)

        expect(response).to have_http_status(:not_found), "as #{user.email}"
        expect(response.body).to be_empty
        expect(response.headers['Content-Disposition']).to be_nil
      end
    end

    it 'answers not found for an id no file has, and for a record with no file attached' do
      empty = FileStore.create!(user: owner, worker: FileStore::REPORT)
      log_in(owner)

      get '/admin/file_stores/999999/download'
      expect(response).to have_http_status(:not_found)
      get download_path(empty)
      expect(response).to have_http_status(:not_found)
    end

    it 'is not sent to a visitor who is not logged in, in any format' do
      ["/admin/file_stores/#{stored_file.id}/download", "/admin/file_stores/#{stored_file.id}/download.csv",
       "/admin/file_stores/#{stored_file.id}/download.json"].each do |path|
        get path

        expect(response).not_to have_http_status(:ok), path
        expect(response.body).not_to include('pat@example.com')
      end
      get "/admin/file_stores/#{stored_file.id}/download"
      expect(response).to redirect_to(login_path)
    end

    it 'is not sent once its owner has logged out' do
      log_in(owner)
      get "/admin/file_stores/#{stored_file.id}/download"
      expect(response).to have_http_status(:ok)

      delete user_session_path
      get "/admin/file_stores/#{stored_file.id}/download"
      expect(response).not_to have_http_status(:ok)
      expect(response.body).not_to include('pat@example.com')
    end

    it 'has a download address for GET only' do
      route_verbs = Rails.application.routes.routes
                         .select { |route| route.defaults[:controller] == 'admin/file_stores' }
                         .map { |route| "#{route.verb} #{route.defaults[:action]}" }

      expect(route_verbs).to eq(['GET download'])
    end
  end

  describe 'the list of current files' do
    it 'links each file to its download address' do
      stored_file
      log_in(owner)
      get '/admin/reports'

      expect(response.body).to include(%(href="http://www.example.com#{download_path(stored_file)}"))
      expect(response.body).not_to include('/rails/active_storage/')
    end
  end

  describe 'Ability' do
    it 'lets a user download their own stored files only' do
      expect(Ability.new(owner).can?(:download, stored_file)).to be(true)
      expect(Ability.new(other_producer).can?(:download, stored_file)).to be(false)
      expect(Ability.new(administrator).can?(:download, stored_file)).to be(false)
      expect(Ability.new(nil).can?(:download, stored_file)).to be(false)
    end

    it 'does not add the Imports menu for a Producer' do
      expect(Ability.new(owner).can?(:read, FileStore)).to be(false)
    end
  end
end
