require 'rails_helper'

RSpec.describe ApplicationController, type: :controller do
  # The global rescue_from is skipped when RAILS_RAISE_ERRORS is set (Cucumber
  # in CI); these examples only mean something when it is installed.
  before do
    skip 'global rescue_from disabled by RAILS_RAISE_ERRORS' unless described_class.rescue_handlers.any? do |klass, _|
      klass == 'StandardError'
    end
  end

  controller do
    def index
      raise 'boom'
    end
  end

  def get_with_referer(referer)
    request.env['HTTP_REFERER'] = referer
    get :index
  end

  describe 'redirect after an unhandled exception' do
    it 'returns to a same-host referer' do
      get_with_referer('http://test.host/tickets/productions')
      expect(response).to redirect_to('http://test.host/tickets/productions')
      expect(flash[:error]).to eq(ApplicationController::GENERIC_ERROR_MESSAGE)
    end

    it 'goes to the root path instead of a foreign referer' do
      get_with_referer('https://evil.example.com/phish')
      expect(response).to redirect_to(root_path)
    end

    it 'goes to the root path when the referer is the page that failed' do
      get_with_referer('http://test.host/anonymous?page=2')
      expect(response).to redirect_to(root_path)
    end

    it 'goes to the root path when the referer is not a parseable URL' do
      get_with_referer('http://test.host/bad path|<>')
      expect(response).to redirect_to(root_path)
    end

    it 'goes to the root path when there is no referer' do
      get :index
      expect(response).to redirect_to(root_path)
    end
  end
end

RSpec.describe ApplicationController, type: :controller do
  controller do
    before_action :require_login, only: :index

    def index
      head :ok
    end

    def back
      redirect_back(fallback_location: '/fallback')
    end
  end

  before do
    routes.draw do
      get 'anonymous/index' => 'anonymous#index'
      get 'anonymous/back' => 'anonymous#back'
    end
  end

  describe '#require_login' do
    it 'stores the requested path, not a full URL, as the place to return to' do
      get :index, params: { page: '2' }

      expect(response).to redirect_to(new_user_session_path)
      expect(session[:return_to]).to eq('/anonymous/index?page=2')
      expect(flash[:error]).to eq('You must be logged in to access this page')
    end
  end

  describe 'redirect_back with raise_on_open_redirects on' do
    it 'returns to a same-host referer' do
      request.env['HTTP_REFERER'] = 'http://test.host/tickets/productions'
      get :back
      expect(response).to redirect_to('http://test.host/tickets/productions')
    end

    it 'goes to the fallback for a foreign referer instead of raising' do
      request.env['HTTP_REFERER'] = 'https://evil.example.com/phish'
      expect { get :back }.not_to raise_error
      expect(response).to redirect_to('/fallback')
    end
  end
end
