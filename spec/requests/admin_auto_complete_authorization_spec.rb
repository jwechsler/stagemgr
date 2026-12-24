require 'rails_helper'

# The order-entry lookups list productions, performances and ticket classes,
# so they need a logged-in staff member.
RSpec.describe 'Admin auto_complete authorization', type: :request do
  let(:production) { FactoryBot.create(:production) }
  let(:performance) { FactoryBot.create(:general_admission, production: production, performance_date: Date.current + 7.days) }
  let!(:ticket_class) { FactoryBot.create(:ticket_class, production: production, class_code: 'ACSPEC') }
  let(:lookup_params) do
    { q: '', production_code: production.production_code, performance_code: performance.performance_code }
  end

  def lookup(action)
    get "/admin/auto_complete/#{action}", params: lookup_params
  end

  context 'when anonymous' do
    %w[production_code performance_code ticket_class_code].each do |action|
      it "sends #{action} to login and returns no data" do
        lookup(action)

        expect(response).to redirect_to(login_path)
        expect(response.body).not_to include(production.name, performance.performance_code, ticket_class.class_code)
      end

      it "answers #{action} as JSON with 401 and returns no data" do
        lookup("#{action}.json")

        expect(response).to have_http_status(:unauthorized)
        expect(response.body).not_to include(production.name, performance.performance_code, ticket_class.class_code)
      end
    end

    it 'sends the bare index route to login' do
      get '/admin/auto_complete'

      expect(response).to redirect_to(login_path)
    end

    # Routed, but the controller has no such action.
    it 'finds no address action' do
      expect { lookup('address') }.to raise_error(AbstractController::ActionNotFound)
    end
  end

  context 'when a Producer' do
    before do
      user = FactoryBot.create(:user, theaters: [production.theater])
      post user_session_path, params: { user_session: { email: user.email, password: 'password' } }
    end

    it 'still reaches performance_code' do
      get '/admin/auto_complete/performance_code', params: { q: '', production_code: 'NO-SUCH-CODE' }

      expect(response).to have_http_status(:ok)
      expect(response.parsed_body).to eq([])
    end

    it 'still answers ticket_class_code' do
      lookup('ticket_class_code')

      expect(response).to have_http_status(:ok)
      expect(response.parsed_body.pluck('code')).to include(ticket_class.class_code)
    end
  end
end
