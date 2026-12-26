require 'rails_helper'

# CanCan::AccessDenied is expected traffic (expired sessions, hidden offers),
# not a crash: it must reach a rescue_from that redirects, never the
# StandardError handler that mails ExceptionNotifier.
RSpec.describe 'CanCan::AccessDenied routing' do
  before { allow(ExceptionNotifier).to receive(:notify_exception) }

  describe ApplicationController, type: :controller do
    controller(ApplicationController) do
      def index
        raise CanCan::AccessDenied, 'Not yours'
      end

      def show
        raise ArgumentError, 'boom'
      end
    end

    it 'redirects a public denial to the root without notifying' do
      get :index

      expect(response).to redirect_to(root_url)
      expect(flash[:notice]).to eq('Not yours')
      expect(ExceptionNotifier).not_to have_received(:notify_exception)
    end

    it 'still notifies for an unexpected error' do
      routes.draw { get 'show' => 'anonymous#show' }
      get :show

      expect(ExceptionNotifier).to have_received(:notify_exception)
    end
  end

  describe Admin::MembershipsController, type: :controller do
    it 'sends an anonymous user to the login page without notifying' do
      allow(controller).to receive(:current_user).and_return(nil)
      get :index

      expect(response).to redirect_to(login_path)
      expect(flash[:alert]).to include('session has expired')
      expect(ExceptionNotifier).not_to have_received(:notify_exception)
    end
  end

  describe 'the admin login check', type: :controller do
    controller(Admin::ApplicationController) do
      def index
        authorize! :read, Theater
        render plain: 'listed'
      end
    end

    before { allow(controller).to receive(:current_user).and_return(nil) }

    it 'sends a page request to the login page and remembers where it was going' do
      get :index

      expect(response).to redirect_to(login_path)
      expect(flash[:alert]).to include('session has expired')
      expect(session[:return_to]).to eq('/admin/application')
    end

    it 'answers a JSON request with 401' do
      get :index, format: :json

      expect(response).to have_http_status(:unauthorized)
      expect(response.body).to be_empty
      expect(session[:return_to]).to be_nil
    end

    it 'answers a script request with 401' do
      get :index, xhr: true

      expect(response).to have_http_status(:unauthorized)
    end

    it 'does not notify' do
      get :index
      get :index, format: :json

      expect(ExceptionNotifier).not_to have_received(:notify_exception)
    end
  end

  describe 'an admin action that makes no authorization check', type: :controller do
    controller(Admin::ApplicationController) do
      def index
        render plain: 'done', status: :created
      end

      def show
        authorize! :read, Theater
        render plain: 'checked'
      end
    end

    let(:user) { FactoryBot.create(:user, :box_office) }

    before do
      routes.draw do
        get 'index' => 'admin/application#index'
        get 'show' => 'admin/application#show'
      end
      allow(controller).to receive(:current_user).and_return(user)
    end

    it 'raises, after notifying' do
      expect { get :index }.to raise_error(CanCan::AuthorizationNotPerformed)
      expect(ExceptionNotifier).to have_received(:notify_exception)
        .with(an_instance_of(CanCan::AuthorizationNotPerformed), hash_including(:env)).once
    end

    context 'when only reporting' do
      before { allow(Rails.configuration.x).to receive(:authorization_check_report_only).and_return(true) }

      it 'notifies and logs, and leaves the response as the action built it' do
        allow(Rails.logger).to receive(:error)
        get :index

        expect(response).to have_http_status(:created)
        expect(response.body).to eq('done')
        expect(ExceptionNotifier).to have_received(:notify_exception)
          .with(an_instance_of(CanCan::AuthorizationNotPerformed), hash_including(:env)).once
        expect(Rails.logger).to have_received(:error).with(/Authorization check missing: .*#index \(GET /)
      end

      it 'keeps the response when the report itself fails' do
        allow(ExceptionNotifier).to receive(:notify_exception).and_raise(IOError, 'mail is down')
        get :index

        expect(response).to have_http_status(:created)
        expect(response.body).to eq('done')
      end
    end

    it 'leaves an action that checks alone' do
      get :show

      expect(response.body).to eq('checked')
      expect(ExceptionNotifier).not_to have_received(:notify_exception)
    end

    # production.rb is not loaded in a spec run, so its setting is read from
    # the file: the value on every line that assigns it, however the
    # configuration object is named there, comment lines left out.
    def report_only_settings(path)
      path.read.scan(/^[^#\n]*\.x\.authorization_check_report_only\s*=(?!=)\s*(\w+)/).flatten
    end

    it 'raises in production: the setting there is false, and set once' do
      expect(report_only_settings(Rails.root.join('config/environments/production.rb'))).to eq(['false'])
    end

    it 'reads the setting however the line is written' do
      file = Pathname.new(Dir.mktmpdir).join('sample.rb')
      file.write(<<~RUBY)
        # config.x.authorization_check_report_only = true
        Rails.application.config.x.authorization_check_report_only = true
        Rails.configuration.x.authorization_check_report_only=false # a note
        raise if config.x.authorization_check_report_only == true
      RUBY

      expect(report_only_settings(file)).to eq(%w[true false])
    ensure
      file&.dirname&.rmtree
    end

    it 'is switched to reporting only by no environment or initializer' do
      files = Rails.root.glob('config/{application.rb,environments/*.rb,initializers/**/*.rb}')

      expect(files.flat_map { |path| report_only_settings(path) }).to all(eq('false'))
      expect(Rails.configuration.x.authorization_check_report_only).not_to be(true)
    end
  end

  it 'gives every admin controller the admin AccessDenied handler' do
    Rails.autoloaders.main.eager_load_dir(Rails.root.join('app/controllers/admin').to_s)
    strays = ApplicationController.descendants
                                  .select { |klass| klass.name&.start_with?('Admin::') }
                                  .reject { |klass| klass <= Admin::ApplicationController }

    expect(strays.map(&:name)).to be_empty
  end
end
