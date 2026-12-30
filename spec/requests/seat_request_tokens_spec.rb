require 'rails_helper'
require Rails.root.join('spec/support/request_login')

# The authenticity token and cart token a seat-map page carries, and the log
# line SeatAssignmentsController writes for a seat request without them.
RSpec.describe 'Seat request tokens', type: :request do
  include RequestLogin

  let(:performance) do
    venue = FactoryBot.create(:venue)
    seat_map = FactoryBot.create(:seat_map, venue: venue)
    production = FactoryBot.create(:production, venue: venue, seat_map: seat_map)
    FactoryBot.create(:ticket_class, production: production, class_code: 'SRTREG')
    FactoryBot.create(:performance, production: production, performance_date: Date.current + 7.days)
  end
  let(:page) { Nokogiri::HTML(response.body) }
  let(:seating_config) { page.at_css('#seating-config') }
  let(:uuid) { seating_config['data-order-id'] }
  let(:cart_token) { seating_config['data-cart-token'] }
  let(:authenticity_token) { page.at_css('meta[name="csrf-token"]')['content'] }
  let(:seat) { SeatAssignment.where(performance_id: performance.id, status: SeatAssignment::AVAILABLE).first }
  let(:log_lines) { [] }

  # The test environment turns the authenticity check off; production has it on.
  around do |example|
    original = ActionController::Base.allow_forgery_protection
    ActionController::Base.allow_forgery_protection = true
    example.run
  ensure
    ActionController::Base.allow_forgery_protection = original
  end

  before do
    FactoryBot.create(:credit_card_payment_type).update!(allow_for_public: true)
    allow(ExceptionNotifier).to receive(:notify_exception)
    allow(Rails.logger).to receive(:info).and_wrap_original do |original, *args, &block|
      log_lines << args.first if args.first.to_s.start_with?('[seat-requests]')
      original.call(*args, &block)
    end
  end

  # Loads the public order page and reads its tokens before the next request
  # replaces the response.
  def open_order_page
    get new_production_performance_order_path(performance.production, performance)
    expect(response).to have_http_status(:ok)
    [uuid, cart_token, authenticity_token]
  end

  def reserve(cart: cart_token, authenticity: authenticity_token, **params)
    post reserve_performance_seat_assignments_path(performance, format: :json),
         params: { id: seat.id, order_uuid: uuid, cart_token: cart }.compact.merge(params),
         headers: { 'X-CSRF-Token' => authenticity }.compact
  end

  def expect_seat_held
    expect(response).to have_http_status(:ok)
    expect(response.parsed_body).to include('id' => seat.id, 'status' => 'assigned', 'order_uuid' => uuid,
                                            'ticket_count' => 1)
    expect(seat.reload).to have_attributes(status: SeatAssignment::TEMPORARY, order_uuid: uuid)
  end

  def token_check_line(authenticity:, cart:, action: 'reserve', signed_in: false)
    "[seat-requests] seat request token check: action=#{action} authenticity=#{authenticity} " \
      "cart=#{cart} signed_in=#{signed_in}"
  end

  it 'the public order page carries both tokens' do
    open_order_page

    expect(CartToken.status(cart_token, uuid)).to eq(:valid)
    form = page.at_css('form.simple_form')
    expect(form.at_css('input[name="ticket_order[uuid]"]')['value']).to eq(uuid)
    expect(CartToken.status(form.at_css('input[name="cart_token"]')['value'], uuid)).to eq(:valid)
    expect(authenticity_token).to be_present
  end

  it 'a reloaded seat map carries a cart token for the same uuid' do
    get performance_seat_assignments_path(performance, format: :html, ticket_order_uuid: 'abc-123')

    expect(CartToken.status(cart_token, 'abc-123')).to eq(:valid)
    expect(log_lines).to be_empty
  end

  it 'logs nothing for a request with both tokens' do
    open_order_page
    reserve

    expect_seat_held
    expect(log_lines).to be_empty
  end

  it 'logs a missing authenticity token and answers as usual' do
    open_order_page
    reserve(authenticity: nil)

    expect_seat_held
    expect(log_lines).to eq([token_check_line(authenticity: 'missing', cart: 'valid')])
  end

  it 'logs an authenticity token that does not match' do
    open_order_page
    reserve(authenticity: 'other')

    expect_seat_held
    expect(log_lines).to eq([token_check_line(authenticity: 'invalid', cart: 'valid')])
  end

  it 'logs one line when both tokens are missing' do
    open_order_page
    reserve(cart: nil, authenticity: nil)

    expect_seat_held
    expect(log_lines).to eq([token_check_line(authenticity: 'missing', cart: 'missing')])
  end

  describe 'a cart token that is' do
    before { open_order_page }

    after do
      expect_seat_held
    end

    it 'missing is logged as missing' do
      reserve(cart: nil)
      expect(log_lines).to eq([token_check_line(authenticity: 'ok', cart: 'missing')])
    end

    it 'altered is logged as invalid' do
      reserve(cart: "x#{cart_token}")
      expect(log_lines).to eq([token_check_line(authenticity: 'ok', cart: 'invalid')])
    end

    it 'expired is logged as invalid' do
      expired = travel_to(25.hours.ago) { CartToken.issue(uuid) }
      reserve(cart: expired)
      expect(log_lines).to eq([token_check_line(authenticity: 'ok', cart: 'invalid')])
    end

    it "another cart's is logged as invalid" do
      reserve(cart: CartToken.issue(SecureRandom.uuid))
      expect(log_lines).to eq([token_check_line(authenticity: 'ok', cart: 'invalid')])
    end
  end

  describe 'for a signed-in staff user' do
    let(:staff) { FactoryBot.create(:user, is_administrator: true) }
    let(:backend_class) do
      FactoryBot.create(:ticket_class, production: performance.production, class_code: 'SRTBACK', web_visible: false)
    end

    before do
      ActionController::Base.allow_forgery_protection = false
      log_in(staff)
      ActionController::Base.allow_forgery_protection = true
      open_order_page
    end

    it 'reserves on the public page and logs nothing' do
      reserve(ticket_class_id: backend_class.id)

      expect_seat_held
      expect(log_lines).to be_empty
    end

    it 'logs signed_in=true when a token is missing' do
      reserve(cart: nil)

      expect_seat_held
      expect(log_lines).to eq([token_check_line(authenticity: 'ok', cart: 'missing', signed_in: true)])
    end

    # The session is emptied for the rest of such a request, so it is answered
    # as for a visitor, whatever the log line read from the session before.
    it 'logs signed_in=true without an authenticity token and answers as for a visitor' do
      reserve(authenticity: nil, ticket_class_id: backend_class.id)

      expect(response).to have_http_status(:unprocessable_entity)
      expect(response.parsed_body['message']).to include('is not available for online purchase')
      expect(seat.reload.status).to eq(SeatAssignment::AVAILABLE)
      expect(log_lines).to eq([token_check_line(authenticity: 'missing', cart: 'valid', signed_in: true)])
    end
  end

  %w[release_temporary commit_reseating rollback_reseating].each do |action|
    it "checks #{action} too" do
      post "/seat_assignments/#{action}.json", params: { order_uuid: SecureRandom.uuid }

      expect(response).to have_http_status(:ok)
      expect(log_lines).to eq([token_check_line(action: action, authenticity: 'missing', cart: 'missing')])
    end
  end

  it 'answers failure to commit_reseating for an unknown uuid, with no error report' do
    unknown = SecureRandom.uuid
    post commit_reseating_seat_assignments_path(format: :json),
         params: { order_uuid: unknown, cart_token: CartToken.issue(unknown) }

    expect(response).to have_http_status(:ok)
    expect(response.parsed_body).to eq('status' => 'failure', 'message' => 'Unable to find the order for these seats',
                                       'current_seat_assignments' => '')
    expect(ExceptionNotifier).not_to have_received(:notify_exception)
  end
end
