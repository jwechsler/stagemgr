require 'rails_helper'

# Imports are for Box Office and Administrators. Every action authorizes
# before it creates a FileStore or queues a job.
RSpec.describe 'Admin imports authorization', type: :request do
  import_jobs = { create: TrgImport, mailing_cards: MailingCardImport, external_contacts: ExternalAddressesImport,
                  bulk_orders: BulkOrderImport, bulk_flex_pass_orders: BulkFlexOrderImport,
                  donation_levels: LglDonorImport }

  let(:production) { FactoryBot.create(:production) }
  let(:import_params) do
    upload = Rack::Test::UploadedFile.new(StringIO.new("a,b\n1,2\n"), 'text/csv', original_filename: 'import.csv')
    { file_store: { datafile: upload }, production: { production_id: production.id },
      theater: { theater_id: production.theater_id }, payment_type: { payment_type_id: '1' } }
  end

  before do
    import_params # creating the production queues jobs of its own
    allow(Resque).to receive(:enqueue)
  end

  def log_in(user)
    post user_session_path, params: { user_session: { email: user.email, password: 'password' } }
  end

  def import_path(action)
    action == :create ? '/admin/imports' : "/admin/imports/#{action}"
  end

  def post_import(action)
    post import_path(action), params: import_params
  end

  it 'covers every action the controller defines' do
    expect(Admin::ImportsController.public_instance_methods(false)).to match_array([:index, *import_jobs.keys])
  end

  context 'when anonymous' do
    it 'sends index to login' do
      get '/admin/imports'

      expect(response).to redirect_to(login_path)
    end

    import_jobs.each_key do |action|
      it "sends #{action} to login without creating or queueing anything" do
        expect { post_import(action) }.not_to change(FileStore, :count)
        expect(response).to redirect_to(login_path)
        expect(Resque).not_to have_received(:enqueue)
      end
    end
  end

  context 'when a Producer' do
    before { log_in(FactoryBot.create(:user, theaters: [production.theater])) }

    it 'refuses index' do
      get '/admin/imports'

      expect(response).to redirect_to(root_path)
      expect(flash[:alert]).to eq('You are not authorized to access this page.')
    end

    import_jobs.each_key do |action|
      it "refuses #{action} without creating or queueing anything" do
        expect { post_import(action) }.not_to change(FileStore, :count)
        expect(response).to redirect_to(root_path)
        expect(flash[:alert]).to eq('You are not authorized to access this page.')
        expect(Resque).not_to have_received(:enqueue)
      end
    end
  end

  { 'a Box Office user' => { is_box_office_user: 1 }, 'an Administrator' => { is_administrator: 1 } }.each do |role, flags|
    context "when #{role}" do
      let(:user) { FactoryBot.create(:user, **flags) }

      before { log_in(user) }

      it 'shows index' do
        get '/admin/imports'

        expect(response).to have_http_status(:ok)
      end

      import_jobs.each do |action, job|
        it "stores the file and queues #{job} for #{action}" do
          expect { post_import(action) }.to change(FileStore, :count).by(1)
          expect(FileStore.last).to have_attributes(user_id: user.id, worker: FileStore::IMPORT)
          expect(Resque).to have_received(:enqueue).with(job, FileStore.last.id, any_args)
        end
      end
    end
  end
end
