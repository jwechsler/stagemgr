require 'rails_helper'
require Rails.root.join('spec/support/authorization_matrix')

# The outcome matchers of the admin authorization matrix. The application
# answers an unexpected error with a redirect, so each matcher has to tell
# that redirect from a real answer.
RSpec.describe 'Admin authorization matrix matchers', :authz, type: :request do
  include RequestLogin
  include AuthorizationMatrix::RequestHelpers

  outcome = lambda do |**fields|
    defaults = { status: 302, location: 'http://www.example.com/', alert: nil, error: nil, raised: nil, notified: [] }
    AuthorizationMatrix::Outcome.new(*defaults.merge(fields).values_at(*AuthorizationMatrix::Outcome.members))
  end
  denied = AuthorizationMatrix::DENIED_ALERT
  expired = AuthorizationMatrix::EXPIRED_ALERT
  matchers = %i[be_admin_denied be_sent_to_login be_authorized be_admin_not_found be_unrouted_action]

  {
    'the refusal redirect' => [outcome.call(alert: denied), :be_admin_denied],
    'the login redirect' => [outcome.call(location: 'http://www.example.com/login', alert: expired), :be_sent_to_login],
    'a page' => [outcome.call(status: 200, location: nil), :be_authorized],
    'a redirect to another admin page' => [outcome.call(location: 'http://www.example.com/admin/orders/1'),
                                           :be_authorized],
    'a form shown again with its errors' => [outcome.call(status: 422, location: nil), :be_authorized],
    'a 404' => [outcome.call(status: 404, location: nil), :be_admin_not_found],
    'a reported missing record' => [outcome.call(error: 'x', notified: [ActiveRecord::RecordNotFound.new]),
                                    :be_admin_not_found],
    'a request that raised for want of an action' =>
      [outcome.call(status: nil, location: nil, raised: AbstractController::ActionNotFound.new), :be_unrouted_action],
    'a reported error' => [outcome.call(error: 'x', notified: [RuntimeError.new]), nil],
    'a reported error that kept the refusal message' =>
      [outcome.call(alert: denied, notified: [RuntimeError.new]), nil],
    'a refusal redirect that also carries an error message' => [outcome.call(alert: denied, error: 'x'), nil],
    'a redirect to the front page with an error message' => [outcome.call(error: 'x'), nil],
    'a redirect to the front page with another alert' => [outcome.call(alert: 'x'), nil],
    'a redirect to the login page without the expiry message' =>
      [outcome.call(location: 'http://www.example.com/login', error: 'x'), nil],
    'two reported errors, one a missing record' =>
      [outcome.call(notified: [ActiveRecord::RecordNotFound.new, RuntimeError.new]), nil],
    'a request that raised' => [outcome.call(status: nil, location: nil, raised: RuntimeError.new), nil],
    'a 403' => [outcome.call(status: 403, location: nil), nil],
    'a 500' => [outcome.call(status: 500, location: nil), nil]
  }.each do |name, (result, only)|
    it "counts #{name} as #{only ? only.to_s.sub('be_', '').tr('_', ' ') : 'none of the outcomes'}" do
      expect(matchers.select { |matcher| send(matcher).matches?(result) }).to eq([only].compact)
    end
  end

  context 'with an action that fails' do
    let(:administrator) { FactoryBot.create(:admin_user) }
    let(:theater_user) { FactoryBot.create(:user, :producer) }

    before do
      # The request makes the controller instance, so there is none to stub.
      allow_any_instance_of(Admin::TheatersController).to receive(:index).and_raise('matrix failure')
    end

    it 'does not count the error redirect as any outcome' do
      log_in(administrator)
      result = matrix_request(:get, '/admin/theaters')

      expect(result.notified.map(&:message)).to eq(['matrix failure'])
      expect(matchers.select { |matcher| send(matcher).matches?(result) }).to be_empty
    end

    it 'does not count an error redirect that follows a refusal as refused' do
      log_in(theater_user)
      get '/admin/users'
      expect(matrix_outcome).to be_admin_denied

      expect(matrix_request(:get, '/admin/theaters')).not_to be_admin_denied
    end
  end
end
