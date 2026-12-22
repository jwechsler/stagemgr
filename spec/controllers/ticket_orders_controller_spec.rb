require 'rails_helper'

# Public checkout at a venue that offers digital tickets: the buyer's delivery
# choice survives Review Order (the Confirm page states it and posts it back
# in a hidden field) and decides whether the placed order is a digital ticket.
# A pickup-only ticket class makes the order pickup whatever is posted.
RSpec.describe TicketOrdersController, type: :controller do
  render_views

  let(:location) { FactoryBot.create(:location) }
  let(:venue) { FactoryBot.create(:venue, location: location) }
  let(:production) { FactoryBot.create(:production, venue: venue) }
  let!(:regular) do
    FactoryBot.create(:ticket_class, production: production, class_code: "TOR#{SecureRandom.hex(2).upcase}",
                                     class_name: 'Regular', ticket_price: 20)
  end
  let!(:student) do
    FactoryBot.create(:ticket_class, production: production, class_code: "TOS#{SecureRandom.hex(2).upcase}",
                                     class_name: 'Student', ticket_price: 10, admission: 'physical_only')
  end
  let(:performance) do
    FactoryBot.create(:performance, production: production, performance_date: Date.current + 7.days,
                                    performance_time: Time.zone.parse('19:00'))
  end
  let(:card) { FactoryBot.create(:credit_card_payment_type, allow_for_public: true) }

  before do
    FactoryBot.create(:visit_block, :digital_ticket, location: location, venues: [venue])
    allow(Resque).to receive(:enqueue)
  end

  def order_params(digital:, lines: { regular => 2 })
    line_items = lines.each_with_index.to_h do |(tc, count), i|
      [i.to_s, { ticket_class_id: tc.id, ticket_count: count }]
    end
    { performance_code: performance.performance_code, production_code: production.production_code,
      payment_type_id: card.id, digital_ticket: digital, uuid: SecureRandom.uuid,
      credit_card_type: 'bogus', credit_card_number: '4111111111111111', credit_card_verification_number: '581',
      credit_card_expiration_month: '01', credit_card_expiration_year: (Date.current.year + 1).to_s,
      address_attributes: { full_name: 'Pat Buyer', email: 'pat@example.com', phone: '312-555-0100',
                            line1: '1 Main St', city: 'Chicago', state: 'IL', zipcode: '60601' },
      ticket_line_items_attributes: line_items }
  end

  def page
    Nokogiri::HTML(response.body)
  end

  def review(digital:, **)
    post :create, params: { commit: 'Review Order', ticket_order: order_params(digital: digital, **) }
    expect(flash[:error]).to be_blank
    expect(assigns(:ticket_order)).to be_processing
    assigns(:ticket_order)
  end

  def place(order, digital:, **)
    patch :update, params: { id: order.id, commit: 'Place Order', ticket_order: order_params(digital: digital, **) }
    expect(flash[:error]).to be_blank
    order.reload
  end

  describe 'without a commit (form shown again)' do
    it 'keeps pickup checked when the buyer chose pickup' do
      post :create, params: { ticket_order: order_params(digital: 'false') }

      expect(assigns(:ticket_order).digital_ticket).to be false
      expect(page.at_css('#ticket_order_digital_ticket_false')['checked']).to eq('checked')
      expect(page.at_css('#ticket_order_digital_ticket_true')['checked']).to be_nil
    end
  end

  describe 'Review Order (Confirm page)' do
    it 'states a digital ticket by email and posts the choice back' do
      review(digital: 'true')

      expect(page.at_css('p.delivery-summary').text.squish).to eq('Tickets: digital ticket by email')
      expect(page.at_css('input[type="hidden"][name="ticket_order[digital_ticket]"]')['value']).to eq('true')
    end

    it 'states pickup and posts the choice back when the buyer chose pickup' do
      review(digital: 'false')

      expect(page.at_css('p.delivery-summary').text.squish).to eq('Tickets: pick up at the box office')
      expect(page.at_css('input[type="hidden"][name="ticket_order[digital_ticket]"]')['value']).to eq('false')
    end

    it 'states pickup and names the pickup-only class when one is on the order' do
      review(digital: 'true', lines: { regular => 1, student => 1 })

      expect(page.at_css('p.delivery-summary').text.squish).to eq('Tickets: pick up at the box office')
      expect(page.at_css('.delivery-summary__pickup-notice').text.squish).to eq(
        'Student tickets must be picked up at the box office, so this order cannot be a digital ticket.'
      )
      expect(page.at_css('input[type="hidden"][name="ticket_order[digital_ticket]"]')['value']).to eq('false')
    end
  end

  describe 'errors at checkout' do
    let(:generic) { ApplicationController::GENERIC_ERROR_MESSAGE }

    def review_with(**address)
      attributes = order_params(digital: 'false')
      attributes[:address_attributes].merge!(address)
      post :create, params: { commit: 'Review Order', ticket_order: attributes }
    end

    { 'Email required' => { email: '' }, 'Billing address incomplete' => { line1: '' },
      'Phone number required' => { phone: '' } }.each do |message, address|
      it "shows the patron '#{message}'" do
        review_with(**address)

        expect(flash[:error]).to eq(message)
        expect(response.body).to include(message)
      end
    end

    it 'shows the patron a card decline' do
      allow_any_instance_of(TicketOrder).to receive(:transition_to!).and_raise(CannotProcessPayment, 'Card declined')
      review_with

      expect(response.body).to include('There was an error while processing your credit card. Card declined')
    end

    it 'shows an anonymous patron only the generic message for an unexpected error' do
      allow_any_instance_of(TicketOrder).to receive(:transition_to!).and_raise(NoMethodError, 'secret detail')
      review_with

      expect(flash[:error]).to eq(generic)
      expect(response.body).to include(generic)
      expect(response.body).not_to match(/secret detail|NoMethodError|\.rb:\d+/)
    end

    it 'shows logged-in staff the text of an unexpected error' do
      allow(controller).to receive(:current_user).and_return(FactoryBot.create(:admin_user))
      allow_any_instance_of(TicketOrder).to receive(:transition_to!).and_raise(NoMethodError, 'secret detail')
      review_with

      expect(flash[:error]).to eq('secret detail')
    end
  end

  describe 'Place Order' do
    it 'places a digital order with a ticket token' do
      order = place(review(digital: 'true'), digital: 'true')

      expect(order).to be_processed
      expect(order).to be_digital_ticket
      expect(order.ticket_token).to be_present
    end

    it 'places a pickup order when the buyer chose pickup' do
      order = place(review(digital: 'false'), digital: 'false')

      expect(order).to be_processed
      expect(order).not_to be_digital_ticket
    end

    it 'places a pickup order when a pickup-only class is on it, whatever is posted' do
      lines = { regular => 1, student => 1 }
      order = place(review(digital: 'true', lines: lines), digital: 'true', lines: lines)

      expect(order).to be_processed
      expect(order).not_to be_digital_ticket
    end
  end
end
