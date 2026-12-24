require 'rails_helper'
require Rails.root.join('spec/support/request_login')

# The System Options page is for box office staff and administrators. A
# theater user is turned away like from any other staff page.
RSpec.describe 'System Options page', type: :request do
  include RequestLogin

  let(:theater) { FactoryBot.create(:theater) }
  let(:denied) { 'You are not authorized to access this page.' }

  before do
    allow(ExceptionNotifier).to receive(:notify_exception)
    Theater.default_theater || FactoryBot.create(:theater, theater_class: Theater::DEFAULT)
  end

  def visit_as(user, path = admin_system_options_path, **)
    log_in(user)
    expect(response).to be_redirect
    get(path, **)
  end

  { 'a box office user' => -> { FactoryBot.create(:user, :box_office) },
    'an administrator' => -> { FactoryBot.create(:admin_user) } }.each do |who, build|
    it "shows the page to #{who}" do
      visit_as(instance_exec(&build))

      expect(response).to have_http_status(:ok)
      expect(response.body).to include('Manage Payment Types', admin_payment_types_path, 'Special Offers')
      expect(flash[:alert]).to be_nil
      expect(ExceptionNotifier).not_to have_received(:notify_exception)
    end
  end

  context 'with a theater user' do
    let(:user) { FactoryBot.create(:user, :producer, theaters: [theater]) }

    it 'turns the user away without showing the page' do
      visit_as(user)

      expect(response).to redirect_to(root_path)
      expect(flash[:alert]).to eq(denied)
      expect(response.body).not_to include('Manage Payment Types')
      expect(ExceptionNotifier).not_to have_received(:notify_exception)
    end

    it 'turns away a theater user with no theater' do
      visit_as(FactoryBot.create(:user, :producer))

      expect(response).to redirect_to(root_path)
      expect(flash[:alert]).to eq(denied)
    end

    it 'turns away a request for JSON or from a script' do
      visit_as(user, "#{admin_system_options_path}.json")
      expect(response).not_to have_http_status(:ok)
      expect(response.body).not_to include('Manage Payment Types')

      get admin_system_options_path, xhr: true
      expect(response).not_to have_http_status(:ok)
      expect(response.body).not_to include('Manage Payment Types')
      expect(ExceptionNotifier).not_to have_received(:notify_exception)
    end

    it 'still opens the pages a theater user works in' do
      visit_as(user, admin_theater_path(theater))

      expect(response).to have_http_status(:ok)
      expect(flash[:alert]).to be_nil
    end
  end

  it 'sends a visitor who is not logged in to the login page' do
    get admin_system_options_path

    expect(response).to redirect_to(login_path)
    expect(response.body).not_to include('Manage Payment Types')
  end
end
