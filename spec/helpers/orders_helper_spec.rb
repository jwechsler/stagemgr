require 'rails_helper'

RSpec.describe OrdersHelper, type: :helper do
  describe '#rescue_error for an anonymous patron' do
    let(:generic) { ApplicationController::GENERIC_ERROR_MESSAGE }

    # current_user is a controller method the bare helper object lacks.
    before { without_partial_double_verification { allow(helper).to receive(:current_user).and_return(nil) } }

    def raised
      yield
    rescue StandardError => e
      e
    end

    # As MembershipOrder#transition_processing_to_processed! does.
    def wrapped(original)
      raised do
        raise original
      rescue StandardError => e
        raise "There was a problem setting up your account. #{e.message}"
      end
    end

    def flash_for(error)
      helper.rescue_error(error)
      helper.flash[:error]
    end

    it 'keeps deliberate messages, pass rules and card errors' do
      expect(flash_for(raised { raise 'No FlexPass with that code exists' })).to eq('No FlexPass with that code exists')
      expect(flash_for(raised { raise Exceptions::PassAlreadyUsedThisWeek, 'Used this week' })).to eq('Used this week')
      expect(flash_for(raised { raise InvalidCreditCard, 'expired' })).to include('expired')
      expect(flash_for(raised { raise Stripe::CardError.new('Your card was declined.', nil) }))
        .to eq('Your card was declined.')
    end

    it 'hides unexpected errors' do
      [NoMethodError.new('secret'), ActiveRecord::StatementInvalid.new('secret'),
       Stripe::AuthenticationError.new('secret')].each do |error|
        expect(flash_for(raised { raise error })).to eq(generic)
      end
    end

    it 'judges a wrapped error by its cause' do
      expect(flash_for(wrapped(Stripe::CardError.new('Your card was declined.', nil))))
        .to eq('There was a problem setting up your account. Your card was declined.')
      expect(flash_for(wrapped(Stripe::AuthenticationError.new('Invalid API key secret')))).to eq(generic)
    end
  end

  # Channel rule: only box office (which never runs validate_web_order) may
  # save orders with no seat-holding tickets. Front-end orders must contain at
  # least one seated (holds_seats) ticket, on both reserved-seating and
  # general-admission performances.
  describe '#validate_web_order seated-ticket requirement' do
    let(:production) { FactoryBot.create(:production_with_reserved_seating) }
    let(:performance) do
      FactoryBot.create(:reserved_seating, production: production,
                                           performance_date: Date.current + 1.day,
                                           performance_time: Time.parse('19:00'))
    end

    before { SeatAssignment.available_seat_assignments(performance) }

    def allocated_class(holds_seats:)
      tc = FactoryBot.create(:ticket_class, production: production, holds_seats: holds_seats)
      tca = performance.ticket_class_allocations.find_or_initialize_by(ticket_class: tc)
      tca.available = true
      tca.save!
      tc
    end

    def web_order(for_performance = performance)
      TicketOrder.new(
        status: Order::NEW,
        performance: for_performance,
        address: FactoryBot.create(:address, phone: '555-555-1234'),
        payment_type: FactoryBot.create(:cash_payment_type)
      )
    end

    def add_non_seat_ticket(order, ticket_class)
      order.ticket_line_items << FactoryBot.build(:ticket_line_item, ticket_class: ticket_class,
                                                                     ticket_count: 1, order: order)
    end

    it 'rejects a front-end reserved-seating order containing only non-seat tickets' do
      addon = allocated_class(holds_seats: false)
      order = web_order
      add_non_seat_ticket(order, addon)

      expect(helper.validate_web_order(order)).to be(false)
      expect(flash[:error]).to include('at least one seated ticket')
    end

    it 'accepts a reserved-seating order once a seated ticket is present' do
      seat_class = allocated_class(holds_seats: true)
      addon = allocated_class(holds_seats: false)
      order = web_order
      sa = performance.seat_assignments.reload.find { |a| a.status == SeatAssignment::AVAILABLE }
      sa.update!(order_uuid: order.uuid, ticket_class_id: seat_class.id, status: SeatAssignment::ASSIGNED)
      order.seats << sa
      order.ticket_line_items << FactoryBot.build(:ticket_line_item, ticket_class: seat_class,
                                                                     ticket_count: 1,
                                                                     seat_assignment_id: sa.id, order: order)
      add_non_seat_ticket(order, addon)

      expect(helper.validate_web_order(order)).to be(true)
    end

    it 'rejects a general-admission order containing only non-seat tickets' do
      ga_performance = FactoryBot.create(:general_admission, performance_date: Date.current + 1.day,
                                                             performance_time: Time.parse('20:00'))
      tc = FactoryBot.create(:ticket_class, production: ga_performance.production, holds_seats: false)
      tca = ga_performance.ticket_class_allocations.find_or_initialize_by(ticket_class: tc)
      tca.available = true
      tca.save!
      order = web_order(ga_performance)
      add_non_seat_ticket(order, tc)

      expect(helper.validate_web_order(order)).to be(false)
      expect(flash[:error]).to include('at least one seated ticket')
    end

    it 'accepts a general-admission order once a seat-holding ticket is present' do
      ga_performance = FactoryBot.create(:general_admission, performance_date: Date.current + 1.day,
                                                             performance_time: Time.parse('20:30'))
      admission = FactoryBot.create(:ticket_class, production: ga_performance.production, holds_seats: true)
      addon = FactoryBot.create(:ticket_class, production: ga_performance.production, holds_seats: false)
      [admission, addon].each do |tc|
        tca = ga_performance.ticket_class_allocations.find_or_initialize_by(ticket_class: tc)
        tca.available = true
        tca.save!
      end
      order = web_order(ga_performance)
      order.ticket_line_items << FactoryBot.build(:ticket_line_item, ticket_class: admission,
                                                                     ticket_count: 1, order: order)
      add_non_seat_ticket(order, addon)

      expect(helper.validate_web_order(order)).to be(true)
    end
  end

  # Channel rule: backend (non-web-visible) classes may only be sold by users
  # with the view_backend_classes ability. The reserve endpoint blocks seated
  # tickets; this validation closes the remaining checkout paths (non-seat
  # add-ons and GA nested attributes).
  describe '#validate_web_order web-visibility requirement' do
    let(:ga_performance) do
      FactoryBot.create(:general_admission, performance_date: Date.current + 1.day,
                                            performance_time: Time.parse('19:30'))
    end

    def allocated_class(web_visible:, holds_seats: true)
      tc = FactoryBot.create(:ticket_class, production: ga_performance.production,
                                            web_visible: web_visible, holds_seats: holds_seats)
      tca = ga_performance.ticket_class_allocations.find_or_initialize_by(ticket_class: tc)
      tca.available = true
      tca.save!
      tc
    end

    def order_with(*classes)
      order = TicketOrder.new(
        status: Order::NEW,
        performance: ga_performance,
        address: FactoryBot.create(:address, phone: '555-555-1234'),
        payment_type: FactoryBot.create(:cash_payment_type)
      )
      classes.each do |tc|
        order.ticket_line_items << FactoryBot.build(:ticket_line_item, ticket_class: tc,
                                                                       ticket_count: 1, order: order)
      end
      order
    end

    it 'rejects an order containing a non-web-visible class for users without the ability' do
      allow(helper).to receive(:can?).with(:view_backend_classes, TicketClassAllocation).and_return(false)
      backend = allocated_class(web_visible: false)
      order = order_with(allocated_class(web_visible: true), backend)

      expect(helper.validate_web_order(order)).to be(false)
      expect(flash[:error]).to include(backend.class_name)
      expect(flash[:error]).to include('not available for online purchase')
    end

    it 'accepts the same order for a user with the ability (box office)' do
      allow(helper).to receive(:can?).with(:view_backend_classes, TicketClassAllocation).and_return(true)
      order = order_with(allocated_class(web_visible: true), allocated_class(web_visible: false))

      expect(helper.validate_web_order(order)).to be(true)
    end

    it 'accepts an all-web-visible order without consulting the ability' do
      order = order_with(allocated_class(web_visible: true))

      expect(helper.validate_web_order(order)).to be(true)
    end
  end

  # Two performances carrying the same "Custom Special Feature" copy must point
  # at the same footnote number, so the calendar prints the note once.
  describe '#special_feature_footnotes_for' do
    def performance_with(markdown)
      Performance.new(special_feature_display_markdown: markdown)
    end

    it 'gives no marker to an inactive feature, even one still in the footnote list' do
      performance = Performance.new
      performance.special_features.build(short_name: 'Retired', status: SpecialFeature::INACTIVE, description: 'x')
      performance.special_features.build(short_name: 'Talkback', status: SpecialFeature::ACTIVE, description: 'y')

      expect(helper.special_feature_footnotes_for(performance, %w[Retired Talkback])).to include('[2]')
      expect(helper.special_feature_footnotes_for(performance, %w[Retired Talkback])).not_to include('[1]')
    end

    it 'gives identical custom copy the same footnote marker' do
      first = performance_with('Post-show discussion')
      second = performance_with('Post-show discussion')
      footnotes = [first.custom_footnote_key, second.custom_footnote_key].compact.uniq

      expect(footnotes.length).to eq(1)
      expect(helper.special_feature_footnotes_for(first, footnotes))
        .to eq(helper.special_feature_footnotes_for(second, footnotes))
    end

    it 'gives distinct custom copy distinct footnote markers' do
      first = performance_with('Open captioned')
      second = performance_with('ASL interpreted')
      footnotes = [first.custom_footnote_key, second.custom_footnote_key].compact.uniq

      expect(footnotes.length).to eq(2)
      expect(helper.special_feature_footnotes_for(first, footnotes)).to include('[1]')
      expect(helper.special_feature_footnotes_for(second, footnotes)).to include('[2]')
    end

    it 'emits nothing for a performance with no special features' do
      expect(helper.special_feature_footnotes_for(performance_with(nil), [])).to eq('')
    end
  end

  describe '#pass_donation_charge_text' do
    def order_paid_with(payment_type, donation: '15', donation_for_other: nil)
      TicketOrder.new(payment_type: payment_type, additional_donation: donation,
                      additional_donation_for_other: donation_for_other, credit_card_number: '4111111111114242')
    end

    it 'says the membership covers the tickets and the donation goes on the card' do
      order = order_paid_with(FactoryBot.create(:membership_payment_type))

      expect(helper.pass_donation_charge_text(order))
        .to eq('Your membership covers the tickets; $15.00 will be charged to your card ending 4242.')
    end

    it 'names a flex pass and totals both donations' do
      order = order_paid_with(FactoryBot.create(:flex_pass_payment_type), donation_for_other: '10')

      expect(helper.pass_donation_charge_text(order))
        .to eq('Your flex pass covers the tickets; $25.00 will be charged to your card ending 4242.')
    end

    it 'says nothing without a donation' do
      expect(helper.pass_donation_charge_text(order_paid_with(FactoryBot.create(:membership_payment_type),
                                                              donation: ''))).to be_nil
    end

    it 'says nothing for a card-paid order' do
      expect(helper.pass_donation_charge_text(order_paid_with(FactoryBot.create(:credit_card_payment_type)))).to be_nil
    end
  end

  describe '#process_order success notice' do
    let(:order) { FactoryBot.create(:ticket_order, :for_a_pair_of_tickets) }

    it 'tells the patron when an additional donation could not be processed' do
      allow(order).to receive(:transition_processing_to_processed!).and_wrap_original do |original, *args|
        original.call(*args).tap { order.additional_donation_failures << { amount: 25, theater: 'Test Theater', reason: 'card_declined' } }
      end

      expect(helper.process_order(order, Order::PROCESSED)).to be(true)
      expect(flash[:notice]).to eq("Order was successfully processed. #{OrdersHelper::DONATION_NOT_PROCESSED_MESSAGE}")
    end

    it 'keeps the plain notice when there was no donation failure' do
      expect(helper.process_order(order, Order::PROCESSED)).to be(true)
      expect(flash[:notice]).to eq('Order was successfully processed')
    end
  end
end
