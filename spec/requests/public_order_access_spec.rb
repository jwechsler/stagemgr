require 'rails_helper'

# PublicOrderAccess: a public order page opens only for the browser session
# that created the order, or for logged-in staff who may read it. Ids are
# sequential, so everyone else gets one 404 that does not say whether the order
# exists. `reset!` starts a new browser session.
RSpec.describe 'Public order access', type: :request do
  # Every public controller that takes an order id in its URL. The member
  # routes are read from the route table, so a new one is covered when added.
  nested_controllers = %w[production_performance_orders flex_pass_offer_orders membership_offer_orders]
  member_routes = lambda do |controllers|
    Rails.application.routes.routes.filter_map do |route|
      next unless controllers.include?(route.defaults[:controller]) && route.required_parts.include?(:id)

      [route.verb.downcase.to_sym, route.path.spec.to_s.delete_suffix('(.:format)')]
    end
  end

  kinds = [TicketOrder, FlexPassOrder, DonationOrder, MembershipOrder]
  routes_for = kinds.index_with { |kind| member_routes.call([kind.model_name.plural, 'orders']) }

  let(:gateway) { PaymentProcessing::BogusGateway.new }
  let(:production) { FactoryBot.create(:production) }
  let!(:regular) { FactoryBot.create(:ticket_class, production: production, class_code: 'POAREG', ticket_price: 20) }
  let(:performance) do
    FactoryBot.create(:performance, production: production, performance_date: Date.current + 7.days,
                                    performance_time: Time.zone.parse('19:00'))
  end
  let(:flex_pass_offer) { FactoryBot.create(:flex_pass_offer, theater: production.theater, redeem_immediately: true) }
  let(:membership_offer) { FactoryBot.create(:membership_offer) }
  let!(:card) { FactoryBot.create(:credit_card_payment_type).tap { |type| type.update!(allow_for_public: true) } }

  before do
    allow(Resque).to receive(:enqueue)
    allow(PaymentProcessing).to receive(:gateway).and_return(gateway)
    # Answer a route without an action as production does (404), not by raising.
    allow(Rails.application).to receive(:env_config).and_wrap_original do |original|
      original.call.merge('action_dispatch.show_exceptions' => :all,
                          'action_dispatch.show_detailed_exceptions' => false)
    end
  end

  def address(**overrides)
    { full_name: 'Pat Buyer', email: 'pat@example.com', phone: '312-555-0100', line1: '1 Main St',
      city: 'Chicago', state: 'IL', zipcode: '60601' }.merge(overrides)
  end

  def billing(**address_overrides)
    { payment_type_id: card.id, credit_card_type: 'bogus', credit_card_number: '4111111111111111',
      credit_card_verification_number: '581', credit_card_expiration_month: '01',
      credit_card_expiration_year: (Date.current.year + 1).to_s, address_attributes: address(**address_overrides) }
  end

  def items_for(kind)
    case kind.name
    when 'TicketOrder'
      { performance_code: performance.performance_code, production_code: production.production_code,
        uuid: SecureRandom.uuid,
        ticket_line_items_attributes: { '0' => { ticket_class_id: regular.id, ticket_count: 2 } } }
    when 'FlexPassOrder' then { flex_pass_line_item_attributes: { flex_pass_offer_id: flex_pass_offer.id } }
    when 'DonationOrder' then { donation_line_items_attributes: { '0' => { amount: 25 } } }
    when 'MembershipOrder' then { membership_line_item_attributes: { membership_offer_id: membership_offer.id } }
    end
  end

  # Buys through the public create action, so this session owns the order.
  # Returns the order this request saved, or nil.
  def buy(kind, commit: 'Order Tickets', **address_overrides)
    last_id = kind.maximum(:id).to_i
    post "/#{kind.model_name.plural}",
         params: { commit: commit, kind.model_name.singular => billing(**address_overrides).merge(items_for(kind)) }
    kind.where('orders.id > ?', last_id).first
  end

  def in_progress(order)
    order.update_columns(status: Order::PROCESSING)
    order.class.find(order.id)
  end

  def someone_elses(kind)
    buy(kind).tap { reset! }
  end

  # Fields that would visibly rewrite the order if the write got through.
  def hostile_params(kind)
    fields = billing(full_name: 'Mallory Intruder', email: 'mallory@example.com')
    { commit: 'Order Tickets', kind.model_name.singular => fields, order: fields }
  end

  def path_to(pattern, id)
    pattern.sub(':production_id', production.id.to_s).sub(':performance_id', performance.id.to_s)
           .sub(':flex_pass_offer_id', flex_pass_offer.id.to_s)
           .sub(':membership_offer_id', membership_offer.id.to_s).sub(':id', id.to_s)
  end

  def request_member(verb, pattern, id, kind)
    public_send(verb, path_to(pattern, id), params: verb == :get ? {} : hostile_params(kind))
  end

  # Everything stored for the order, as the database has it now.
  def stored(order)
    fresh = Order.find(order.id)
    { order: fresh.attributes, address: Address.find(fresh.address_id).attributes,
      line_items: LineItem.where(order_id: order.id).order(:id).map(&:attributes),
      payments: Payment.where(order_id: order.id).order(:id).map(&:attributes),
      totals: [Order.count, Payment.count, Address.count] }
  end

  def log_in(user)
    post user_session_path, params: { user_session: { email: user.email, password: 'password' } }
    get '/admin' # a session that did not take would redirect to the login page
    expect(response.location.to_s).not_to include('login', 'user_session')
  end

  it 'finds the known member routes in the route table' do
    expect(routes_for[TicketOrder]).to include([:get, '/ticket_orders/:id'], [:get, '/ticket_orders/:id/edit'],
                                               [:post, '/ticket_orders/:id/confirm'], [:patch, '/ticket_orders/:id'],
                                               [:put, '/ticket_orders/:id'], [:delete, '/ticket_orders/:id'],
                                               [:get, '/orders/:id'])
    expect(routes_for[FlexPassOrder]).to include([:post, '/flex_pass_orders/:id/confirm'])
    expect(routes_for[DonationOrder]).to include([:get, '/donation_orders/:id'], [:patch, '/donations/:id'])
    expect(routes_for[MembershipOrder]).to include([:get, '/membership_orders/:id/confirm'])
  end

  kinds.each do |kind|
    describe "someone else's #{kind.model_name.human.downcase}" do
      { 'finished' => false, 'in progress' => true }.each do |state, open|
        routes_for[kind].each do |verb, pattern|
          it "is a 404 at #{verb.upcase} #{pattern} when #{state}, and is unchanged" do
            order = someone_elses(kind)
            in_progress(order) if open
            before = stored(order)
            request_member(verb, pattern, order.id, kind)

            expect(response).to have_http_status(:not_found)
            expect(response.body).not_to include('Pat Buyer', 'pat@example.com')
            expect(stored(order)).to eq(before)
          end
        end
      end

      it 'answers exactly as an id that does not exist, on every member route' do
        order = someone_elses(kind)
        missing_id = Order.maximum(:id) + 1000

        aggregate_failures do
          routes_for[kind].each do |verb, pattern|
            answers = [order.id, missing_id].map do |id|
              request_member(verb, pattern, id, kind)
              [response.status, response.location, response.media_type, response.body]
            end
            expect(answers.first).to eq(answers.last), "#{verb.upcase} #{pattern} tells the two ids apart"
            expect(answers.first.first).to eq(404)
          end
        end
      end

      it 'is a 404 for the JSON format too' do
        order = someone_elses(kind)
        get "/#{kind.model_name.plural}/#{order.id}.json"

        expect(response).to have_http_status(:not_found)
        expect(response.body).not_to include('Pat Buyer')
      end

      it 'stays closed to a session that created a different order' do
        order = in_progress(someone_elses(kind))
        # A donation for every kind: the test gateway has only one subscription id.
        mine = buy(DonationOrder)
        expect(session[:public_order_ids]).to eq([mine.id])
        get "/#{kind.model_name.plural}/#{order.id}/edit"

        expect(response).to have_http_status(:not_found)
      end

      # The control for the examples above: the same write is a real one.
      it 'is rewritten by the same PATCH when the session that created it sends it' do
        order = in_progress(buy(kind))
        patch "/#{kind.model_name.plural}/#{order.id}", params: hostile_params(kind)

        expect(Order.find(order.id).address.full_name).to eq('Mallory Intruder')
      end
    end
  end

  describe 'nested order routes, which only build new orders' do
    member_routes.call(nested_controllers).each do |verb, pattern|
      it "is a 404 at #{verb.upcase} #{pattern}" do
        order = someone_elses(TicketOrder)
        before = stored(order)
        # The path's parents are created here, ahead of the comparison.
        path_to(pattern, order.id)
        request_member(verb, pattern, order.id, TicketOrder)

        expect(response).to have_http_status(:not_found)
        expect(stored(order)).to eq(before)
      end
    end
  end

  describe 'the browser that created the order' do
    it 'walks a ticket order from create through edit, review, confirm and place to show' do
      order = buy(TicketOrder, commit: 'Review Order')
      expect(response).to have_http_status(:ok)
      expect(order.status).to eq(Order::PROCESSING)

      get "/ticket_orders/#{order.id}/edit"
      expect(response).to have_http_status(:ok)
      expect(response.body).to include('Pat Buyer')

      patch "/ticket_orders/#{order.id}",
            params: { commit: 'Review Order', ticket_order: billing(full_name: 'Pat Q. Buyer') }
      expect(response).to have_http_status(:ok)
      expect(response.body).to include('please confirm your ticket reservation')
      expect(TicketOrder.find(order.id)).to have_attributes(status: Order::PROCESSING)

      patch "/ticket_orders/#{order.id}", params: { commit: 'Place Order', ticket_order: billing }
      expect(response).to have_http_status(:ok)
      expect(TicketOrder.find(order.id)).to have_attributes(status: Order::PROCESSED, total_paid: 40)

      get "/ticket_orders/#{order.id}"
      expect(response).to have_http_status(:ok)
      get "/ticket_orders/#{order.id}/edit"
      expect(response).to redirect_to("/ticket_orders/#{order.id}")
    end

    it 'is not refused at POST /ticket_orders/:id/confirm' do
      order = buy(TicketOrder, commit: 'Review Order')
      post "/ticket_orders/#{order.id}/confirm"

      expect(response).not_to have_http_status(:not_found)
    end

    it 'walks a flex pass order from an incomplete create through edit and place to show' do
      order = buy(FlexPassOrder, line1: '')
      expect(order.status).to eq(Order::NEW)
      expect(response).to redirect_to("/flex_pass_orders/#{order.id}")
      follow_redirect!
      expect(response).to redirect_to("/flex_pass_orders/#{order.id}/edit")
      follow_redirect!
      expect(response).to have_http_status(:ok)
      expect(response.body).to include('Pat Buyer')

      patch "/flex_pass_orders/#{order.id}", params: { flex_pass_order: billing }
      expect(FlexPassOrder.find(order.id).status).to eq(Order::PROCESSED)

      get "/flex_pass_orders/#{order.id}"
      expect(response).to have_http_status(:ok)
      expect(response.body).to include(order.flex_pass.code)
    end

    # A refused donation or membership is not saved: the form is shown again
    # and posts a new create, so there is no saved order to edit in between.
    { DonationOrder => '', MembershipOrder => '/confirm' }.each do |kind, page|
      it "walks a #{kind.model_name.human.downcase} from a refused create to its finished page" do
        expect(buy(kind, line1: '')).to be_nil
        expect(response).to have_http_status(:ok)
        expect(response.body).to include('Billing address incomplete')

        order = buy(kind)
        expect(order.status).to eq(Order::PROCESSED)
        get "/#{kind.model_name.plural}/#{order.id}#{page}"
        expect(response).to have_http_status(:ok)
      end

      it "can open the edit page of a #{kind.model_name.human.downcase} that is in progress" do
        order = in_progress(buy(kind))
        get "/#{kind.model_name.plural}/#{order.id}/edit"

        expect(response).to have_http_status(:ok)
        expect(response.body).to include('Pat Buyer')
      end
    end

    it 'keeps its order when staff log in and out of the same browser mid-checkout' do
      order = buy(TicketOrder, commit: 'Review Order')
      log_in(FactoryBot.create(:user, is_box_office_user: 1))
      delete user_session_path
      get "/ticket_orders/#{order.id}/edit"

      expect(response).to have_http_status(:ok)
    end
  end

  describe 'a finished flex pass order that shows its code' do
    it 'shows the code to the buyer and to no other session' do
      order = buy(FlexPassOrder)
      code = order.flex_pass.code
      expect(code).to be_present
      get "/flex_pass_orders/#{order.id}"
      expect(response.body).to include(code)

      reset!
      ["/flex_pass_orders/#{order.id}", "/flex_pass_orders/#{order.id}/edit", "/orders/#{order.id}"].each do |path|
        get path
        expect(response).to have_http_status(:not_found)
        expect(response.body).not_to include(code)
      end
    end
  end

  describe 'logged-in staff' do
    let(:box_office) { FactoryBot.create(:user, is_box_office_user: 1) }
    let(:other_theater) { FactoryBot.create(:theater) }
    let(:producer) { FactoryBot.create(:user, theaters: [other_theater]) }

    kinds.each do |kind|
      it "lets the box office open a #{kind.model_name.human.downcase} it did not create, until it logs out" do
        order = in_progress(someone_elses(kind))
        expect(Ability.new(box_office).can?(:read, order)).to be(true)
        log_in(box_office)
        get "/#{kind.model_name.plural}/#{order.id}/edit"
        expect(response).to have_http_status(:ok)
        expect(response.body).to include('Pat Buyer')

        delete user_session_path
        get "/#{kind.model_name.plural}/#{order.id}/edit"
        expect(response).to have_http_status(:not_found)
      end
    end

    # A theater user reads the ticket orders of their own theaters and no
    # others; a donation with no theater credited belongs to none of them.
    [TicketOrder, DonationOrder].each do |kind|
      it "refuses a Producer another theater's #{kind.model_name.human.downcase}" do
        order = in_progress(someone_elses(kind))
        expect(producer.theater_ids).not_to include(production.theater_id)
        expect(Ability.new(producer).can?(:read, order)).to be(false)
        log_in(producer)
        get "/#{kind.model_name.plural}/#{order.id}/edit"

        expect(response).to have_http_status(:not_found)
        expect(response.body).not_to include('Pat Buyer')
      end
    end

    it "lets a Producer open a ticket order for their own theater's production" do
      order = in_progress(someone_elses(TicketOrder))
      own_producer = FactoryBot.create(:user, theaters: [production.theater])
      expect(Ability.new(own_producer).can?(:read, order)).to be(true)
      log_in(own_producer)
      get "/ticket_orders/#{order.id}/edit"

      expect(response).to have_http_status(:ok)
      expect(response.body).to include('Pat Buyer')
    end

    # The write half of the staff exception: opening an order takes :read, but
    # changing one must take :update, which Ability gives no Producer on a
    # donation, including one credited to their own theater.
    it 'does not let a Producer who may only read a donation order rewrite it' do
      order = in_progress(someone_elses(DonationOrder))
      order.update_columns(theater_id: other_theater.id)
      ability = Ability.new(producer)
      expect([ability.can?(:read, order), ability.can?(:update, order)]).to eq([true, false])
      log_in(producer)
      before = stored(order)
      patch "/donation_orders/#{order.id}", params: hostile_params(DonationOrder)

      expect(stored(order)).to eq(before)
    end

    [FlexPassOrder, MembershipOrder].each do |kind|
      it "refuses a Producer another theater's #{kind.model_name.human.downcase}, which Ability does not let them read" do
        order = in_progress(someone_elses(kind))
        expect(Ability.new(producer).can?(:read, order)).to be(false)
        log_in(producer)
        get "/#{kind.model_name.plural}/#{order.id}/edit"

        expect(response).to have_http_status(:not_found)
        expect(response.body).not_to include('Pat Buyer')
      end
    end
  end

  describe 'an order saved before a later step of create fails' do
    [TicketOrder, DonationOrder, FlexPassOrder, MembershipOrder].each do |kind|
      it "is still remembered for the buyer (#{kind.name})" do
        controller = "#{kind.name.pluralize}Controller".constantize
        allow_any_instance_of(controller).to receive(:render).and_raise(StandardError, 'late failure')
        order = buy(kind)
        expect(order).to be_present
        expect(session[:public_order_ids]).to include(order.id)
      end
    end
  end

  describe 'the session list' do
    it 'keeps the 20 most recent orders and drops the oldest' do
      orders = Array.new(20) { buy(DonationOrder) }
      get "/donation_orders/#{orders.first.id}"
      expect(response).to have_http_status(:ok)

      orders << buy(DonationOrder)
      expect(orders.map(&:id).uniq.size).to eq(21)
      expect(session[:public_order_ids]).to eq(orders.last(20).map(&:id))

      statuses = [orders.first, orders.second, orders.last].map do |order|
        get "/donation_orders/#{order.id}"
        response.status
      end
      expect(statuses).to eq([404, 200, 200])
    end
  end
end
