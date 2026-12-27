require 'rails_helper'
require Rails.root.join('spec/support/authorization_matrix/matchers')
require Rails.root.join('spec/support/request_login')

# A form posted without a current authenticity token is answered with a
# request to try again, on public and admin pages alike, and is not filed as
# an error. Every other exception is handled as before.
RSpec.describe 'A form posted from an out-of-date page', type: :request do
  include RequestLogin

  let(:message) { 'Your page was out of date. Please try again.' }
  let(:login_page) { "http://www.example.com#{new_user_session_path}" }
  let(:login_params) { { user_session: { email: 'nobody@example.com', password: 'wrong' } } }

  before { allow(ExceptionNotifier).to receive(:notify_exception) }

  # The test environment turns the token check off; these examples run with it
  # on, as production does.
  def with_token_check
    original = ActionController::Base.allow_forgery_protection
    ActionController::Base.allow_forgery_protection = true
    yield
  ensure
    ActionController::Base.allow_forgery_protection = original
  end

  around { |example| with_token_check { example.run } }

  it 'has the wording the page shows' do
    expect(ApplicationController::OUT_OF_DATE_PAGE_MESSAGE).to eq(message)
  end

  describe 'on a public page' do
    it 'returns to the page the form was on with the message, and files no error report' do
      post user_session_path, params: login_params, headers: { 'HTTP_REFERER' => login_page }

      expect(response).to redirect_to(login_page)
      expect(flash[:error]).to eq(message)
      expect(ExceptionNotifier).not_to have_received(:notify_exception)

      follow_redirect!
      expect(response.body).to include(message)
      expect(response.body).not_to include(ApplicationController::GENERIC_ERROR_MESSAGE)
    end

    # A failed login shows the form again at /user_session, which answers POST only.
    it 'goes to the login page with the message when the form was shown again by a failed login' do
      post user_session_path, params: login_params,
                              headers: { 'HTTP_REFERER' => "http://www.example.com#{user_session_path}" }

      expect(response).to redirect_to(new_user_session_path)
      expect(flash[:error]).to eq(message)

      follow_redirect!
      expect(response).to have_http_status(:ok)
      expect(response.body).to include(message)
    end

    it 'goes to the login page instead of a referer on another host' do
      post user_session_path, params: login_params, headers: { 'HTTP_REFERER' => 'https://other.example.net/login' }

      expect(response).to redirect_to(new_user_session_path)
      expect(flash[:error]).to eq(message)
    end

    it 'goes to the login page when the referer is missing, blank or not a URL' do
      [{}, { 'HTTP_REFERER' => '' }, { 'HTTP_REFERER' => 'http://www.example.com/bad path|<>' }].each do |headers|
        post user_session_path, params: login_params, headers: headers

        expect(response).to redirect_to(new_user_session_path)
        expect(flash[:error]).to eq(message)
      end
    end

    it 'goes to the login page when no route answers the referer' do
      post user_session_path, params: login_params,
                              headers: { 'HTTP_REFERER' => 'http://www.example.com/no/such/page' }

      expect(response).to redirect_to(new_user_session_path)
      expect(flash[:error]).to eq(message)
    end

    # Production mounts the app at /tickets, beside the theater's static pages.
    context 'when the app is mounted below the root of the site' do
      def post_login_from(referer)
        post '/user_session', params: login_params, headers: { 'SCRIPT_NAME' => '/tickets', 'HTTP_REFERER' => referer }
      end

      it 'returns to a page inside the mount point' do
        post_login_from('http://www.example.com/tickets/login')

        expect(response).to redirect_to('http://www.example.com/tickets/login')
        expect(flash[:error]).to eq(message)
      end

      it 'goes to the login page from a page outside the mount point' do
        %w[http://www.example.com/login http://www.example.com/tickets-info/login].each do |referer|
          post_login_from(referer)

          expect(response.location).to eq('http://www.example.com/tickets/user_session/new')
        end
      end
    end

    it 'answers a JSON request with 422 and the message' do
      post user_session_path, params: login_params, as: :json

      expect(response).to have_http_status(:unprocessable_entity)
      expect(response.parsed_body).to eq('error' => message)
      expect(ExceptionNotifier).not_to have_received(:notify_exception)
    end

    it 'answers a script request with 422 and the message' do
      post user_session_path, params: login_params, xhr: true

      expect(response).to have_http_status(:unprocessable_entity)
      expect(response.parsed_body).to eq('error' => message)
    end

    it 'does not log anyone in' do
      user = FactoryBot.create(:user)
      post user_session_path, params: { user_session: { email: user.email, password: 'password' } }

      expect(flash[:error]).to eq(message)
      get admin_orders_path
      expect(response).to redirect_to(login_path)
    end
  end

  describe 'on an admin page' do
    let(:user) { FactoryBot.create(:admin_user) }
    let(:order) { FactoryBot.create(:donation_order, status: Order::HOLD) }
    let(:order_page) { "http://www.example.com/admin/orders/#{order.id}/edit" }

    before do
      ActionController::Base.allow_forgery_protection = false
      log_in(user)
      ActionController::Base.allow_forgery_protection = true
    end

    it 'returns to the page with the message, leaves the order alone and files no error report' do
      post cancel_admin_order_path(order), headers: { 'HTTP_REFERER' => order_page }

      expect(response).to redirect_to(order_page)
      expect(flash[:error]).to eq(message)
      expect(flash[:alert]).to be_nil
      expect(Order.exists?(order.id)).to be(true)
      expect(order.reload.status).to eq(Order::HOLD)
      expect(ExceptionNotifier).not_to have_received(:notify_exception)
    end

    # A membership order form shown again by a failed POST is at this address,
    # where a GET reaches only ApplicationController's "unavailable" index.
    it 'goes to the root path when a GET to the referer only says the page is unavailable' do
      post cancel_admin_order_path(order),
           headers: { 'HTTP_REFERER' => "http://www.example.com#{admin_membership_orders_path}" }

      expect(response).to redirect_to(root_path)
      expect(flash[:error]).to eq(message)
    end

    it 'goes to the root page with the message when the referer is a report address that only answers POST' do
      post cancel_admin_order_path(order),
           headers: { 'HTTP_REFERER' => "http://www.example.com#{donations_total_admin_reports_path}" }

      expect(response).to redirect_to(root_path)
      follow_redirect!
      expect(response).to have_http_status(:ok)
      expect(response.body).to include(message)
    end

    it 'goes to the root path when the referer is blank, on another host or the failed-login page' do
      ['', 'https://other.example.net/admin/orders', "http://www.example.com#{user_session_path}"].each do |referer|
        post cancel_admin_order_path(order), headers: { 'HTTP_REFERER' => referer }

        expect(response).to redirect_to(root_path)
        expect(flash[:error]).to eq(message)
      end
    end

    it 'answers a JSON request with 422 and the message' do
      post cancel_admin_order_path(order), as: :json

      expect(response).to have_http_status(:unprocessable_entity)
      expect(response.parsed_body).to eq('error' => message)
      expect(order.reload.status).to eq(Order::HOLD)
    end

    it 'still answers a refused request as a refusal' do
      producer = FactoryBot.create(:user, :producer)
      ActionController::Base.allow_forgery_protection = false
      log_in(producer)

      post cancel_admin_order_path(order)

      expect(response).to redirect_to(root_path)
      expect(flash[:alert]).to eq(AuthorizationMatrix::DENIED_ALERT)
      expect(flash[:error]).to be_nil
    end
  end

  # RAILS_RAISE_ERRORS leaves the general handler out; the examples above do
  # not depend on it.
  describe 'beside the general handler' do
    before { skip 'global rescue_from disabled by RAILS_RAISE_ERRORS' if ENV['RAILS_RAISE_ERRORS'].present? }

    let(:error) { ActiveRecord::StatementInvalid.new('Unknown column') }

    it 'leaves any other exception its general message and error report' do
      allow(TicketOrder).to receive(:find_by).and_raise(error)
      allow(Rails.logger).to receive(:error)

      get '/ticket_orders/1/edit', headers: { 'HTTP_REFERER' => login_page }

      expect(flash[:error]).to eq(ApplicationController::GENERIC_ERROR_MESSAGE)
      expect(ExceptionNotifier).to have_received(:notify_exception).with(error, env: kind_of(Hash)).once
    end

    it 'is handled ahead of the general handler' do
      handlers = ApplicationController.rescue_handlers.map(&:first)

      expect(handlers.index('ActionController::InvalidAuthenticityToken')).to be > handlers.index('StandardError')
    end
  end
end
