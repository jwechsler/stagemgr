require 'rails_helper'

# The two checks every admin controller inherits from
# Admin::ApplicationController, seen together: the login check before an
# action and the check after it that the action asked for permission.
# spec/controllers/access_denied_routing_spec.rb has the basic cases; these
# are the ways the two meet each other and the other error handlers.
RSpec.describe 'Admin authorization check', type: :controller do
  controller(Admin::ApplicationController) do
    # Asks for no permission.
    def index
      render plain: 'done', status: :created
    end

    def create
      flash[:notice] = 'Saved.'
      redirect_to '/admin/somewhere'
    end

    def update
      render json: { saved: true }
    end

    # Asks for permission.
    def show
      authorize! :read, Theater
      render plain: 'checked'
    end

    def edit
      authorize! :manage, :something_nobody_may
      render plain: 'never'
    end

    def destroy
      raise CanCan::AccessDenied
    end

    def new
      raise ArgumentError, 'boom'
    end
  end

  let(:notified) { [] }
  let(:user) { FactoryBot.create(:user, :box_office) }

  before do
    routes.draw do
      root to: 'admin/application#index'
      get 'login' => 'admin/application#index'
      %w[index create update show edit destroy new].each { |action| get action => "admin/application##{action}" }
    end
    allow(ExceptionNotifier).to receive(:notify_exception) { |error, *| notified << error }
    allow(controller).to receive(:current_user).and_return(user)
  end

  def report_only!(value = true)
    allow(Rails.configuration.x).to receive(:authorization_check_report_only).and_return(value)
  end

  shared_examples 'the login check and a refusal come first' do
    context 'when nobody is logged in' do
      let(:user) { nil }

      it 'sends a page request to the login page without running the action or reporting' do
        get :index

        expect(response).to redirect_to('/login')
        expect(response.body).not_to include('done')
        expect(notified).to be_empty
      end

      it 'answers a JSON request with 401 without running the action or reporting' do
        get :update, format: :json

        expect(response).to have_http_status(:unauthorized)
        expect(response.body).to be_empty
        expect(notified).to be_empty
      end

      it 'answers a script request with 401 without running the action or reporting' do
        get :create, xhr: true

        expect(response).to have_http_status(:unauthorized)
        expect(flash[:notice]).to be_nil
        expect(notified).to be_empty
      end
    end

    it 'leaves an action that asks for permission alone' do
      get :show

      expect(response.body).to eq('checked')
      expect(notified).to be_empty
    end

    it 'refuses, without reporting, when the permission is not held' do
      get :edit

      expect(response).to redirect_to('/')
      expect(flash[:alert]).to eq('You are not authorized to access this page.')
      expect(notified).to be_empty
    end

    it 'refuses, without reporting, when the action refuses by hand' do
      get :destroy

      expect(response).to redirect_to('/')
      expect(flash[:alert]).to eq('You are not authorized to access this page.')
      expect(notified).to be_empty
    end

    it 'reports an unexpected error as itself, once' do
      get :new

      expect(notified.map(&:class)).to eq([ArgumentError])
    end
  end

  context 'when a missing check raises (every environment but production)' do
    it_behaves_like 'the login check and a refusal come first'

    it 'raises for a rendered page, a redirect and a JSON answer alike' do
      expect { get :index }.to raise_error(CanCan::AuthorizationNotPerformed)
      expect { get :create }.to raise_error(CanCan::AuthorizationNotPerformed)
      expect { get :update, format: :json }.to raise_error(CanCan::AuthorizationNotPerformed)
      expect(notified.map(&:class)).to eq([CanCan::AuthorizationNotPerformed] * 3)
    end

    it 'raises for a script request' do
      expect { get :index, xhr: true }.to raise_error(CanCan::AuthorizationNotPerformed)
    end

    it 'raises whatever the role' do
      [FactoryBot.create(:admin_user), FactoryBot.create(:user)].each do |other|
        allow(controller).to receive(:current_user).and_return(other)

        expect { get :index }.to raise_error(CanCan::AuthorizationNotPerformed)
      end
    end

    it 'raises when the setting is anything but true' do
      [false, nil, 'true', 1, ActiveSupport::OrderedOptions.new].each do |value|
        report_only!(value)

        expect { get :index }.to raise_error(CanCan::AuthorizationNotPerformed), "did not raise for #{value.inspect}"
      end
    end
  end

  context 'when a missing check is only reported (production)' do
    before { report_only! }

    it_behaves_like 'the login check and a refusal come first'

    it 'keeps a redirect and its flash message, and reports once' do
      get :create

      expect(response).to redirect_to('/admin/somewhere')
      expect(flash[:notice]).to eq('Saved.')
      expect(flash[:alert]).to be_nil
      expect(flash[:error]).to be_nil
      expect(notified.map(&:class)).to eq([CanCan::AuthorizationNotPerformed])
    end

    it 'keeps a JSON answer, and reports once' do
      get :update, format: :json

      expect(response).to have_http_status(:ok)
      expect(response.media_type).to eq('application/json')
      expect(response.parsed_body).to eq('saved' => true)
      expect(notified.map(&:class)).to eq([CanCan::AuthorizationNotPerformed])
    end

    it 'keeps the answer to a script request, and reports once' do
      get :index, xhr: true

      expect(response).to have_http_status(:created)
      expect(response.body).to eq('done')
      expect(notified.map(&:class)).to eq([CanCan::AuthorizationNotPerformed])
    end

    it 'names the controller, action and address in the log, and nothing from the request body' do
      logged = []
      allow(Rails.logger).to receive(:error) { |line| logged << line }
      get :index, params: { card_number: '4242424242424242' }

      expect(logged.size).to eq(1)
      expect(logged.first).to match(/\AAuthorization check missing: \S+#index \(GET \S+\)\z/)
      expect(logged.first).not_to include('4242')
    end

    it 'reports each request that misses the check' do
      get :index
      get :index

      expect(notified.size).to eq(2)
    end
  end
end
