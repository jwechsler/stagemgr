require 'rails_helper'

# An unexpected error reaches the log and ExceptionNotifier in full, but only
# logged-in staff see its text.
RSpec.describe 'Unexpected errors on public pages', type: :request do
  let(:generic) { ApplicationController::GENERIC_ERROR_MESSAGE }
  let(:error) { ActiveRecord::StatementInvalid.new('Unknown column secret_column') }

  before do
    allow(TicketOrder).to receive(:find_by).and_raise(error)
    allow(ExceptionNotifier).to receive(:notify_exception)
    allow(Rails.logger).to receive(:error)
  end

  def visit_failing_page
    get '/ticket_orders/1/edit', headers: { 'HTTP_REFERER' => "http://www.example.com#{new_user_session_path}" }
  end

  it 'shows an anonymous visitor only the generic message' do
    visit_failing_page

    expect(flash[:error]).to eq(generic)
    expect(response.body).not_to match(/secret_column|StatementInvalid|\.rb:\d+/)

    follow_redirect!
    expect(response.body).to include(generic)
    expect(response.body).not_to match(/secret_column|StatementInvalid|\.rb:\d+/)
  end

  it 'still logs the error and notifies' do
    visit_failing_page

    expect(Rails.logger).to have_received(:error).with('Exception: Unknown column secret_column')
    expect(ExceptionNotifier).to have_received(:notify_exception).with(error, env: kind_of(Hash)).once
  end

  it 'still shows logged-in staff the error text' do
    user = FactoryBot.create(:user)
    post user_session_path, params: { user_session: { email: user.email, password: 'password' } }
    visit_failing_page

    expect(flash[:error]).to eq('An unexpected error occurred at /ticket_orders/1/edit: Unknown column secret_column. ' \
                                'An error report has been filed with the administrator')
  end

  it 'treats a failing session lookup as anonymous' do
    allow(UserSession).to receive(:find).and_raise(ActiveRecord::ConnectionNotEstablished, 'db-host refused')
    visit_failing_page

    expect(flash[:error]).to eq(generic)
  end
end
