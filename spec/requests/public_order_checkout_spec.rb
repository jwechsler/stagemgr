require 'rails_helper'

# PublicOrderCheckout: what the public order pages accept from a buyer. Each
# request goes through the real public routes; nobody is logged in unless the
# example says so.
RSpec.describe 'Public order checkout', type: :request do
  payment_error = 'That payment method is not available online.'
  action_error = 'That action is not available online.'

  let(:gateway) { PaymentProcessing::BogusGateway.new }
  let(:production) { FactoryBot.create(:production) }
  let!(:regular) { FactoryBot.create(:ticket_class, production: production, class_code: 'POCREG', ticket_price: 20) }
  let!(:pay_what_you_can) do
    FactoryBot.create(:ticket_class, production: production, class_code: 'POCPWYC', ticket_price: 20,
                                     ticket_type: TicketClass::DONATION)
  end
  let(:performance) do
    FactoryBot.create(:performance, production: production, performance_date: Date.current + 7.days,
                                    performance_time: Time.zone.parse('19:00'))
  end
  let!(:card) { FactoryBot.create(:credit_card_payment_type).tap { |type| type.update!(allow_for_public: true) } }
  let!(:staff_types) do
    { cash: :cash_payment_type, check: :check_payment_type, external: :external_payment_type }.transform_values do |name|
      FactoryBot.create(name).tap { |type| type.update!(allow_for_public: false, allow_for_box_office: true) }
    end
  end

  before do
    ServiceItemTemplate.create!(name: 'POCFEE', description: 'Web fee', amount: 3.5, facility_fee: 1.25)
    production.update!(override_service_items: 'POCFEE')
    allow(Resque).to receive(:enqueue)
    allow(PaymentProcessing).to receive(:gateway).and_return(gateway)
    allow(gateway).to receive(:purchase).and_call_original
  end

  def log_in(user)
    post user_session_path, params: { user_session: { email: user.email, password: 'password' } }
  end

  def billing(**overrides)
    { payment_type_id: card.id, credit_card_type: 'bogus', credit_card_number: '4111111111111111',
      credit_card_verification_number: '581', credit_card_expiration_month: '01',
      credit_card_expiration_year: (Date.current.year + 1).to_s,
      address_attributes: { full_name: 'Pat Buyer', email: 'pat@example.com', phone: '312-555-0100',
                            line1: '1 Main St', city: 'Chicago', state: 'IL', zipcode: '60601' } }.merge(overrides)
  end

  def line(ticket_class = regular, count = 2, **overrides)
    { '0' => { ticket_class_id: ticket_class.id, ticket_count: count }.merge(overrides) }
  end

  def ticket_params(**overrides)
    billing(performance_code: performance.performance_code, production_code: production.production_code,
            uuid: SecureRandom.uuid, ticket_line_items_attributes: line).merge(overrides)
  end

  # Posts a new ticket order and returns the saved order, or nil.
  def create_order(commit = 'Order Tickets', **overrides)
    post '/ticket_orders', params: { commit: commit, ticket_order: ticket_params(**overrides) }
    TicketOrder.order(:id).last
  end

  def reviewed_order
    order = create_order('Review Order')
    expect(order.status).to eq(Order::PROCESSING)
    order
  end

  def update_order(order, commit = 'Order Tickets', **overrides)
    patch "/ticket_orders/#{order.id}",
          params: { commit: commit, ticket_order: billing.except(:address_attributes).merge(overrides) }
    TicketOrder.find(order.id)
  end

  # The order as the controller built it, saved or not.
  def built_order
    controller.instance_variable_get(:@ticket_order)
  end

  def decline_every_charge
    allow(gateway).to receive(:purchase)
      .and_return(ActiveMerchant::Billing::Response.new(false, 'Card declined', {}))
  end

  def expect_nothing_sold
    expect(Order.where(status: [Order::PROCESSED, Order::FULFILLED])).to be_empty
    expect(Payment.count).to eq(0)
    expect(gateway).not_to have_received(:purchase)
  end

  describe 'a ticket order bought normally' do
    it 'is reviewed, then placed and charged for tickets and fee' do
      order = update_order(reviewed_order)

      expect(order.status).to eq(Order::PROCESSED)
      expect(order.payments.map(&:class)).to eq([CreditCardPayment])
      expect(order.total_paid).to eq(43.5)
      expect(gateway).to have_received(:purchase).once.with(4350, anything, anything)
    end

    it 'is placed in one step with the fee added once' do
      order = create_order

      expect(order.status).to eq(Order::PROCESSED)
      expect(order.service_line_items.map(&:amount)).to eq([3.5])
      expect(order.total_paid).to eq(43.5)
    end
  end

  describe 'status' do
    [Order::PROCESSED, Order::FULFILLED, Order::HOLD].each do |status|
      it "ignores #{status} on create" do
        expect(create_order('Review Order', status: status).status).to eq(Order::PROCESSING)
        expect_nothing_sold
      end

      it "ignores #{status} on update" do
        order = reviewed_order

        expect(update_order(order, 'Review Order', status: status).status).to eq(Order::PROCESSING)
        expect_nothing_sold
      end
    end

    it 'ignores a status posted with no button on update' do
      order = reviewed_order
      patch "/ticket_orders/#{order.id}", params: { ticket_order: { status: Order::PROCESSED } }

      expect(TicketOrder.find(order.id).status).to eq(Order::PROCESSING)
      expect_nothing_sold
    end

    ['Hold', 'Fulfill', 'Print Tickets', 'Update Note'].each do |label|
      it "refuses the staff button '#{label}' on create" do
        expect(create_order(label)).to be_nil
        expect(response.body).to include(action_error)
        expect_nothing_sold
      end

      it "refuses the staff button '#{label}' on update" do
        order = reviewed_order

        expect(update_order(order, label).status).to eq(Order::PROCESSING)
        expect(response.body).to include(action_error)
        expect_nothing_sold
      end
    end
  end

  describe 'payment type' do
    %i[cash check external].each do |name|
      it "refuses #{name} on create" do
        expect(create_order(payment_type_id: staff_types[name].id)).to be_nil
        expect(response.body).to include(payment_error)
        expect_nothing_sold
      end

      it "refuses #{name} on update and keeps the saved type" do
        order = update_order(reviewed_order, payment_type_id: staff_types[name].id)

        expect(order).to have_attributes(status: Order::PROCESSING, payment_type_id: card.id)
        expect(response.body).to include(payment_error)
        expect_nothing_sold
      end
    end

    it 'refuses an order with no payment type' do
      expect(create_order(payment_type_id: '')).to be_nil
      expect(response.body).to include(payment_error)
      expect_nothing_sold
    end

    it 'refuses a public type the performance does not take' do
      # Another public type is left, so the form still has something to offer.
      FactoryBot.create(:flex_pass_payment_type).update!(allow_for_public: true)
      performance.restricted_payment_types << card

      expect(create_order).to be_nil
      expect(response.body).to include(payment_error)
      expect_nothing_sold
    end

    it 'refuses cash on the public page even for logged-in box office staff' do
      log_in(FactoryBot.create(:user, is_box_office_user: 1))

      expect(create_order(payment_type_id: staff_types[:cash].id)).to be_nil
      expect(response.body).to include(payment_error)
      expect_nothing_sold
    end
  end

  describe 'manual authorization code' do
    let(:fake) { { credit_card_number: '1111', credit_card_confirmation_code: 'FAKE' } }

    before { decline_every_charge }

    it 'does not stand in for the charge on create' do
      order = create_order(**fake)

      expect(order&.status).not_to eq(Order::PROCESSED)
      expect(built_order.credit_card_confirmation_code).to be_nil
      expect(Payment.count).to eq(0)
    end

    it 'does not stand in for the charge on update' do
      order = update_order(reviewed_order, **fake)

      expect(order.status).to eq(Order::PROCESSING)
      expect(Payment.count).to eq(0)
    end

    it 'does not stand in for the charge for box office staff using the public page' do
      log_in(FactoryBot.create(:user, is_box_office_user: 1))

      expect(create_order(**fake)&.status).not_to eq(Order::PROCESSED)
      expect(Payment.count).to eq(0)
    end

    it 'is never recorded in place of the gateway authorization' do
      allow(gateway).to receive(:purchase).and_call_original
      payment = create_order(credit_card_confirmation_code: 'FAKE').payments.first

      expect(gateway).to have_received(:purchase).once
      expect(payment.confirmation_code).to be_present
      expect(payment.confirmation_code).not_to eq('FAKE')
    end

    context 'with the admin order form' do
      before { card.update!(allow_theater_user_holds: true) }

      def place_as(user)
        log_in(user)
        post '/admin/ticket_orders',
             params: { submit_action: 'Place Order', uuid: SecureRandom.uuid, ticket_order: ticket_params(**fake) }
        TicketOrder.order(:id).last
      end

      it 'still records a manual authorization for the box office, without a charge' do
        order = place_as(FactoryBot.create(:user, is_box_office_user: 1))

        expect(order.status).to eq(Order::PROCESSED)
        expect(order.payments.first).to have_attributes(class: CreditCardPayment, confirmation_code: 'FAKE')
        expect(gateway).not_to have_received(:purchase)
      end

      it 'does not skip the charge for a Producer, who may not confirm cards' do
        order = place_as(FactoryBot.create(:user, theaters: [production.theater]))

        expect(controller.instance_variable_get(:@ticket_order)).to be_present
        expect(order&.status).not_to eq(Order::PROCESSED)
        expect(Payment.count).to eq(0)
      end
    end
  end

  describe 'staff-only fields' do
    # A swipe that was read would fail to parse and stop the order.
    let(:staff_fields) { { notes: 'Comp them', check_number: '1234', credit_card_swipe: '%Bgarbage?' } }

    it 'ignores notes, check number and swipe on create' do
      order = create_order(**staff_fields)

      expect(order).to have_attributes(status: Order::PROCESSED, notes: nil)
      expect(built_order).to have_attributes(check_number: nil, credit_card_swipe: nil)
    end

    it 'ignores notes, check number and swipe on update' do
      order = reviewed_order
      order.update_columns(notes: 'Staff wrote this')
      order = update_order(order, **staff_fields)

      expect(order).to have_attributes(status: Order::PROCESSED, notes: 'Staff wrote this')
      expect(built_order).to have_attributes(check_number: nil, credit_card_swipe: nil)
    end
  end

  describe 'special request' do
    it 'stores a value the form offers' do
      order = create_order('Review Order', special_request: TicketOrder::STAIRS)

      expect(order.special_request).to eq(TicketOrder::STAIRS)
    end

    it 'does not store anything else on create' do
      expect(create_order('Review Order', special_request: 'Free text').special_request).to be_blank
    end

    it 'keeps the saved value when anything else is posted on update' do
      order = create_order('Review Order', special_request: TicketOrder::STAIRS)

      expect(update_order(order, special_request: 'Free text').special_request).to eq(TicketOrder::STAIRS)
    end
  end

  describe 'service fees' do
    it 'ignores fees posted on create' do
      order = create_order(service_line_items_attributes: { '0' => { description: 'Web fee', amount: 0, facility_fee: 0 } })

      expect(order.service_line_items.map(&:amount)).to eq([3.5])
      expect(order.total_paid).to eq(43.5)
    end

    { 'removed' => { _destroy: 1 }, 'zeroed' => { amount: 0 } }.each do |change, attributes|
      it "charges the fee although the buyer posted it #{change}" do
        order = reviewed_order
        fee = order.service_line_items.first
        order = update_order(order, service_line_items_attributes: { '0' => { id: fee.id, **attributes } })

        expect(order.service_line_items.map(&:id)).to eq([fee.id])
        expect(order.service_line_items.first.amount).to eq(3.5)
        expect(order.total_paid).to eq(43.5)
        expect(gateway).to have_received(:purchase).once.with(4350, anything, anything)
      end
    end

    it 'puts back a missing fee before charging' do
      order = reviewed_order
      order.service_line_items.destroy_all
      order = update_order(order)

      expect(order.service_line_items.map(&:amount)).to eq([3.5])
      expect(order.total_paid).to eq(43.5)
    end
  end

  describe 'ticket lines' do
    ['-1', '1.5', 'two'].each do |count|
      it "refuses a ticket count of #{count}" do
        lines = line(regular, 3).merge('1' => { ticket_class_id: pay_what_you_can.id, ticket_count: count })

        expect(create_order(ticket_line_items_attributes: lines)).to be_nil
        expect(response.body).to include('Ticket quantities must be whole numbers')
        expect_nothing_sold
      end
    end

    it 'refuses a negative count on update and keeps the saved line' do
      order = reviewed_order
      saved = order.ticket_line_items.find_by(ticket_class: regular)
      order = update_order(order, ticket_line_items_attributes: { '0' => { id: saved.id, ticket_count: -2 } })

      expect(order.status).to eq(Order::PROCESSING)
      expect(saved.reload.ticket_count).to eq(2)
      expect_nothing_sold
    end

    it 'ignores a price on a normal class' do
      order = create_order(ticket_line_items_attributes: line(regular, 1, price_override: '1'))

      expect(order.ticket_line_items.map(&:price)).to eq([20])
      expect(order.total_paid).to eq(23.5)
    end

    it 'honours a positive price on a pay-what-you-can class' do
      order = create_order(ticket_line_items_attributes: line(pay_what_you_can, 1, price_override: '7'))

      expect(order.status).to eq(Order::PROCESSED)
      expect(order.total_paid).to eq(10.5)
    end

    %w[-5 0].each do |price|
      it "refuses a price of #{price} on a pay-what-you-can class" do
        order = create_order(ticket_line_items_attributes: line(pay_what_you_can, 1, price_override: price))

        expect(order).to be_nil
        expect(response.body).to include('Ticket prices must be greater than zero.')
        expect_nothing_sold
      end
    end

    it 'refuses a price of 0 on update and keeps the saved price' do
      order = create_order('Review Order', ticket_line_items_attributes: line(pay_what_you_can, 1, price_override: '7'))
      saved = order.ticket_line_items.first
      order = update_order(order, ticket_line_items_attributes: { '0' => { id: saved.id, price_override: '0' } })

      expect(order.status).to eq(Order::PROCESSING)
      expect(response.body).to include('Ticket prices must be greater than zero.')
      expect(saved.reload.price_override).to eq(7)
      expect_nothing_sold
    end
  end

  describe 'an order that is already paid' do
    it 'gains no unpaid tickets from a public update' do
      order = create_order
      update_order(order, ticket_line_items_attributes: line(regular, 5))

      expect(TicketOrder.find(order.id).ticket_line_items.sum(:ticket_count)).to eq(2)
    end
  end

  describe 'reserved seats' do
    let(:reserved_production) { FactoryBot.create(:production_with_reserved_seating) }
    let(:seated) { FactoryBot.create(:ticket_class, production: reserved_production, class_code: 'POCSEAT', ticket_price: 20) }
    let(:reserved) do
      FactoryBot.create(:reserved_seating, production: reserved_production, performance_date: Date.current + 7.days,
                                           performance_time: Time.zone.parse('19:00'))
    end
    let(:uuid) { SecureRandom.uuid }
    let(:other_uuid) { SecureRandom.uuid }
    let(:seats) do
      SeatAssignment.available_seat_assignments(reserved)
      reserved.ticket_class_allocations.find_or_initialize_by(ticket_class: seated).update!(available: true)
      reserved.seat_assignments.reload.first(2)
    end
    let(:mine) { seats.first.tap { |seat| hold(seat, uuid) } }
    let(:theirs) { seats.last.tap { |seat| hold(seat, other_uuid) } }

    def hold(seat, order_uuid)
      seat.update!(order_uuid: order_uuid, ticket_class_id: seated.id, status: SeatAssignment::TEMPORARY)
    end

    def order_seat(seat, commit = 'Order Tickets')
      create_order(commit, performance_code: reserved.performance_code, production_code: reserved_production.production_code,
                           uuid: uuid, ticket_line_items_attributes: line(seated, 1, seat_assignment_id: seat.id))
    end

    it 'sells a seat held for this order' do
      order = order_seat(mine)

      expect(order.status).to eq(Order::PROCESSED)
      expect(order.seats).to eq([mine])
      expect(mine.reload.status).to eq(SeatAssignment::ASSIGNED)
    end

    it "refuses a seat held for someone else's order" do
      theirs

      expect(order_seat(theirs)).to be_nil
      expect(response.body).to include('not held for this order')
      expect(theirs.reload).to have_attributes(order_uuid: other_uuid, order_id: nil, status: SeatAssignment::TEMPORARY)
      expect_nothing_sold
    end

    it "refuses to add a seat held for someone else's order on update" do
      order = order_seat(mine, 'Review Order')
      theirs
      update_order(order, ticket_line_items_attributes: line(seated, 1, seat_assignment_id: theirs.id))

      expect(TicketLineItem.where(seat_assignment_id: theirs.id)).to be_empty
      expect(theirs.reload).to have_attributes(order_uuid: other_uuid, order_id: nil, status: SeatAssignment::TEMPORARY)
      expect_nothing_sold
    end
  end

  describe 'donation, flex pass and membership orders' do
    let(:flex_pass_offer) { FactoryBot.create(:flex_pass_offer, theater: production.theater) }
    let(:membership_offer) { FactoryBot.create(:membership_offer) }
    let(:kinds) do
      { DonationOrder => { donation_line_items_attributes: { '0' => { amount: 25 } } },
        FlexPassOrder => { flex_pass_line_item_attributes: { flex_pass_offer_id: flex_pass_offer.id } },
        MembershipOrder => { membership_line_item_attributes: { membership_offer_id: membership_offer.id } } }
    end

    def buy(kind, **overrides)
      name = kind.model_name.singular
      post "/#{name}s", params: { name => billing(**kinds[kind], **overrides) }
      kind.order(:id).last
    end

    { DonationOrder => 25, FlexPassOrder => 100 }.each do |kind, price|
      it "completes and charges a #{kind.model_name.human.downcase}" do
        order = buy(kind)

        expect(order.status).to eq(Order::PROCESSED)
        expect(order.total_paid).to eq(price)
        expect(gateway).to have_received(:purchase).once.with(price * 100, anything, anything)
      end
    end

    [DonationOrder, FlexPassOrder, MembershipOrder].each do |kind|
      it "does not change or charge again a #{kind.model_name.human.downcase} that is already paid" do
        order = buy(kind)
        expect(order.status).to eq(Order::PROCESSED)
        stored = lambda do
          [Order.find(order.id).attributes, LineItem.where(order_id: order.id).order(:id).map(&:attributes),
           Payment.where(order_id: order.id).order(:id).map(&:attributes)]
        end
        before = stored.call
        name = kind.model_name.singular
        patch "/#{name}s/#{order.id}", params: { name => billing(**kinds[kind], hold_under: 'Changed later') }

        expect(stored.call).to eq(before)
      end
    end

    # The test gateway sets up the subscription but reports no first payment.
    it 'completes a membership order' do
      order = buy(MembershipOrder)

      expect(order.status).to eq(Order::PROCESSED)
      expect(order.membership.profile_id).to eq('TESTSUBSCRIPTION')
      expect(flash[:info]).to include("You've been successfully set up")
    end

    [DonationOrder, FlexPassOrder, MembershipOrder].each do |kind|
      it "ignores staff-only fields on a #{kind.model_name.human.downcase}" do
        order = buy(kind, status: Order::FULFILLED, notes: 'Comp them', check_number: '1', credit_card_swipe: '%Bgarbage?')

        expect(order).to have_attributes(status: Order::PROCESSED, notes: nil)
      end

      it "refuses cash for a #{kind.model_name.human.downcase}" do
        order = buy(kind, payment_type_id: staff_types[:cash].id, status: Order::PROCESSED)

        expect(order).to be_nil
        expect(response.body).to include(payment_error)
        expect_nothing_sold
      end
    end

    [DonationOrder, FlexPassOrder].each do |kind|
      it "does not take a confirmation code in place of the charge for a #{kind.model_name.human.downcase}" do
        decline_every_charge
        order = buy(kind, credit_card_number: '1111', credit_card_confirmation_code: 'FAKE')

        expect(order&.status).not_to eq(Order::PROCESSED)
        expect(Payment.count).to eq(0)
      end
    end

    it 'keeps the acknowledgement name on a donation' do
      expect(buy(DonationOrder, hold_under: 'A Friend').hold_under).to eq('A Friend')
    end

    it 'stores seating the membership form offers' do
      expect(buy(MembershipOrder, special_request: Membership::FRONT_ROW).special_request).to eq(Membership::FRONT_ROW)
    end

    it 'does not store any other seating on a membership order' do
      order = buy(MembershipOrder, special_request: 'Free text')

      expect(order).to have_attributes(status: Order::PROCESSED, special_request: be_blank)
    end
  end
end
