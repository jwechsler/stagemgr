require 'rails_helper'

# The public new-order form offers a digital ticket, preselected, only at a
# venue whose location has a digital-ticket visit block.
RSpec.describe ProductionPerformanceOrdersController, type: :controller do
  render_views

  let(:location) { FactoryBot.create(:location) }
  let(:digital_venue) { FactoryBot.create(:venue, location: location) }
  let(:plain_venue) { FactoryBot.create(:venue, location: FactoryBot.create(:location)) }

  before do
    FactoryBot.create(:credit_card_payment_type, allow_for_public: true)
    FactoryBot.create(:visit_block, :digital_ticket, location: location, venues: [digital_venue])
  end

  def new_order_page(venue)
    production = FactoryBot.create(:production, venue: venue)
    FactoryBot.create(:ticket_class, production: production, class_code: "PPO#{SecureRandom.hex(2).upcase}")
    performance = FactoryBot.create(:performance, production: production, performance_date: Date.current + 7.days,
                                                  performance_time: Time.zone.parse('19:00'))
    get :new, params: { production_id: production.id, performance_id: performance.id }
    expect(response).to have_http_status(:ok)
    Nokogiri::HTML(response.body)
  end

  it 'offers the delivery choice with digital preselected at a digital venue' do
    page = new_order_page(digital_venue)

    expect(assigns(:ticket_order).digital_ticket).to be true
    expect(page.at_css('fieldset.delivery-choice legend').text).to eq('How would you like your tickets?')
    expect(page.at_css('#ticket_order_digital_ticket_true')['checked']).to eq('checked')
    expect(page.at_css('#ticket_order_digital_ticket_false')['checked']).to be_nil
  end

  it 'leaves the choice out and the order not digital at a venue without a digital block' do
    page = new_order_page(plain_venue)

    expect(assigns(:ticket_order).digital_ticket).to be_falsey
    expect(page.at_css('fieldset.delivery-choice')).to be_nil
  end

  describe 'when building the order fails' do
    let(:performance) { FactoryBot.create(:performance, performance_date: Date.current + 7.days) }

    before do
      allow(controller).to receive(:create_ticket_order_for_performance).and_raise(NoMethodError, 'secret detail')
      allow(Rails.logger).to receive(:error)
    end

    def failed_page
      get :new, params: { production_id: performance.production_id, performance_id: performance.id }
      expect(response).to have_http_status(:internal_server_error)
      expect(Rails.logger).to have_received(:error).with(/secret detail/)
      expect(Rails.logger).to have_received(:error).with(/\.rb:\d+/)
      response.body
    end

    it 'shows an anonymous visitor only the generic message' do
      expect(failed_page).to eq(ApplicationController::GENERIC_ERROR_MESSAGE)
    end

    it 'shows staff the message without a backtrace' do
      allow(controller).to receive(:current_user).and_return(FactoryBot.create(:admin_user))

      expect(failed_page).to eq('Error: secret detail')
    end
  end
end
