require 'rails_helper'
require Rails.root.join('spec/support/authorization_matrix')

# A theater user and the records of a theater that is not theirs. Every
# routed address of the order, production and performance controllers that
# names a record is asked for with another theater's record in it, in each
# format, and must be refused exactly as an id no record has is refused, with
# the record left as it was. The order lists and their searches are asked the
# same way, and so are the orders a theater user never sees: pass and
# membership orders, and donations credited to no theater.
RSpec.describe 'Theater user and the records of another theater', :authz, type: :request do
  include RequestLogin
  include AuthorizationMatrix::RequestHelpers

  inventory = AuthorizationMatrix::Inventory

  # Which of theater B's records fills each address segment, by controller.
  # A segment may name several: the address is asked for once with each.
  segments = {
    'admin/orders' => { id: %i[ticket_order_b donation_order_b pass_order_b membership_order_a] },
    'admin/ticket_orders' => { id: %i[ticket_order_b] },
    'admin/donation_orders' => { id: %i[donation_order_b donation_order_unowned] },
    'admin/flex_pass_orders' => { id: %i[pass_order_b pass_order_a] },
    'admin/membership_orders' => { id: %i[membership_order_a] },
    'admin/refund_orders' => { order_id: %i[ticket_order_b donation_order_b], ticket_order_id: %i[ticket_order_b] },
    'admin/exchange_ticket_orders' => { ticket_order_id: %i[ticket_order_b] },
    'admin/order_reviews' => { order_id: %i[ticket_order_b] },
    'admin/service_line_items' => { id: %i[service_line_item_b] },
    'admin/productions' => { theater_id: %i[theater_b], id: %i[production_b] },
    'admin/performances' => { theater_id: %i[theater_b], production_id: %i[production_b], id: %i[performance_b] },
    'admin/ticket_classes' => { theater_id: %i[theater_b], production_id: %i[production_b], id: %i[ticket_class_b] },
    'admin/performance' => { id: %i[performance_b] }
  }.freeze

  before(:all) do
    @world = AuthorizationMatrix::World.build
    w = @world
    pass_order = lambda do |theater|
      FactoryBot.create(:flex_pass_order, flex_pass_offer: w.offer_house, address: w.patron_pass_holder)
                .tap { |order| order.update_columns(theater_id: theater.id) }
    end
    @extras = {
      pass_order_a: pass_order.call(w.theater_a),
      pass_order_b: pass_order.call(w.theater_b),
      membership_order_a: FactoryBot.create(:membership_order).tap { |o| o.update_columns(theater_id: w.theater_a.id) },
      donation_order_unowned: FactoryBot.create(:donation_order, status: Order::PROCESSED,
                                                                 address: w.patron_unrelated),
      service_line_item_b: FactoryBot.create(:service_line_item, order: w.ticket_order_b)
    }
  end

  after(:all) { DatabaseCleaner.clean_with(:deletion) }

  let(:world) { @world }

  before { allow(Resque).to receive(:enqueue) }

  # One example here makes several hundred requests, more than one visitor is
  # allowed in five minutes.
  around do |example|
    enabled = Rack::Attack.enabled
    Rack::Attack.enabled = false
    example.run
  ensure
    Rack::Attack.enabled = enabled
  end

  def record(key)
    @extras.fetch(key) { world[key] }
  end

  def as(persona)
    log_in(world.user(persona))
    raise "could not log in as #{persona}" unless response.redirect?
  end

  # A request's flash is still in the session during the next request. A
  # request that sets none in between leaves each answer with only its own.
  def ask(verb, path, **)
    get '/login'
    matrix_request(verb, path, **)
  end

  # Everything about the two theaters' records a request could alter.
  def snapshot
    tables = [Order, LineItem, Payment, SeatAssignment, Production, TicketClass, Theater, Address]
    counts = tables.to_h { |model| [model.name, model.unscoped.count] }
    stamps = tables.to_h { |model| [model.name, model.unscoped.maximum(:updated_at)] }
    [counts, stamps, Performance.unscoped.order(:id).map { |p| p.attributes.except('updated_at') }]
  end

  # The addresses a route answers at, one per combination of records, each
  # paired with the same address carrying an id no record has in place of
  # the last segment.
  def addresses_for(route, names)
    template = route.path.spec.to_s.sub('(.:format)', '')
    keys = template.scan(/:(\w+)/).flatten.map(&:to_sym)
    choices = keys.map { |key| names.fetch(key) }
    choices.first.product(*choices.drop(1)).map do |combination|
      ids = combination.map { |name| record(name).id }
      fill = ->(values) { keys.zip(values).reduce(template) { |path, (key, value)| path.sub(":#{key}", value.to_s) } }
      [fill.call(ids), fill.call(ids[0...-1] + [AuthorizationMatrix::MISSING_ID])]
    end
  end

  # What a form would post, so that a refusal is not merely a complaint about
  # an empty form.
  def posted
    order = { notes: 'Changed', hold_under: 'Changed', status: Order::CANCELED }
    { submit_action: 'Update Note', notes: 'Changed', accessibility: 'wheelchair',
      ticket_order: order.merge(performance_code: world.performance_a.performance_code),
      donation_order: order, flex_pass_order: order, membership_order: order,
      production: { name: 'Changed' }, performance: { status: 'Cancelled' },
      ticket_class: { class_name: 'Changed' } }
  end

  # Words that appear on a page only when it shows theater B's records.
  def tell_tales
    [world.production_b.name, world.patron_order_b.last_name, world.patron_donor_b.last_name,
     world.performance_b.performance_code]
  end

  segments.each do |controller, names|
    routes = inventory.routes.select do |route|
      route.defaults[:controller] == controller && route.path.spec.to_s.sub('(.:format)', '').include?(':')
    end

    AuthorizationMatrix::PRODUCERS.each do |persona|
      # Theater B's own user is the control: they are not refused everything.
      next if persona == :producer_other

      formats = persona == :producer_own ? ['', '.json', '.xml'] : ['']

      it "#{controller}: #{persona} is refused every address naming another theater's record" do
        before = snapshot
        as(persona)
        wrong = []

        routes.each do |route|
          key = "#{controller}##{route.defaults[:action]}"
          unrouted = AuthorizationMatrix::ROUTED_WITHOUT_ACTION.include?(key)
          route.verb.split('|').each do |verb|
            addresses_for(route, names).product(formats).each do |(path, missing_path), format|
              label = "#{verb} #{path}#{format}"
              options = verb == 'GET' ? {} : { params: posted }
              outcome = ask(verb.downcase.to_sym, "#{path}#{format}", **options)
              if unrouted
                wrong << "#{label}: #{outcome}" unless outcome.no_action? || outcome.denied?
                next
              end
              wrong << "#{label}: #{outcome}" unless outcome.denied?
              wrong << "#{label}: the answer shows the record" if tell_tales.any? { |word| response.body.include?(word) }
              unknown = ask(verb.downcase.to_sym, "#{missing_path}#{format}", **options)
              next if unknown.signature == outcome.signature && unknown.notified.empty?

              wrong << "#{label}: an id no record has is answered differently: #{unknown}"
            end
          end
        end

        expect(wrong).to be_empty, wrong.join("\n")
        expect(snapshot).to eq(before)
      end
    end
  end

  it 'covers the member routes of every order, production and performance controller' do
    covered = segments.keys.sum do |controller|
      inventory.routes.count do |route|
        route.defaults[:controller] == controller && route.path.spec.to_s.sub('(.:format)', '').include?(':')
      end
    end

    expect(covered).to be > 90
  end

  describe "theater B's own user, as a control" do
    it 'opens the same records the others are refused' do
      as(:producer_other)
      theater = world.theater_b
      production = "/admin/theaters/#{theater.id}/productions/#{world.production_b.id}"

      ["/admin/orders/#{world.ticket_order_b.id}", "/admin/ticket_orders/#{world.ticket_order_b.id}",
       "/admin/donation_orders/#{world.donation_order_b.id}", "/admin/theaters/#{theater.id}", production,
       "#{production}/performances/#{world.performance_b.id}",
       "/admin/performances/#{world.performance_b.id}/seating_quickview"].each do |path|
        expect(ask(:get, path)).to be_authorized, path
      end
    end

    it 'is refused the pass order that carries their theater, and every staff action on their own order' do
      as(:producer_other)
      order = world.ticket_order_b
      before = snapshot

      expect(ask(:get, "/admin/flex_pass_orders/#{record(:pass_order_b).id}")).to be_admin_denied
      expect(ask(:get, "/admin/orders/#{record(:pass_order_b).id}")).to be_admin_denied
      { cancel: :post, fulfill: :get, fulfill_without_printing: :post, unclaimed: :get }.each do |action, verb|
        expect(ask(verb, "/admin/orders/#{order.id}/#{action}")).to be_admin_denied, action.to_s
      end
      { cancel: :post, convert_to_donation: :post, reprint: :get, split: :get, add_to: :get,
        issue_paper_ticket: :patch, issue_digital_ticket: :patch }.each do |action, verb|
        expect(ask(verb, "/admin/ticket_orders/#{order.id}/#{action}")).to be_admin_denied, action.to_s
      end
      expect(ask(:get, "/admin/orders/#{order.id}/refund_orders/new")).to be_admin_denied
      expect(ask(:post, "/admin/orders/#{order.id}/refund_orders")).to be_admin_denied
      expect(ask(:post, "/admin/orders/#{order.id}/review/resolve")).to be_admin_denied
      expect(ask(:delete, "/admin/service_line_items/#{record(:service_line_item_b).id}")).to be_admin_denied
      expect(snapshot).to eq(before)
    end
  end

  describe 'acting on several orders at once' do
    %w[orders ticket_orders donation_orders].each do |controller|
      it "/admin/#{controller}/fulfill_selected is refused to every theater user, for their own orders too" do
        ids = world.ids(%i[ticket_order_a ticket_order_b donation_order_a donation_order_b])

        AuthorizationMatrix::PRODUCERS.each do |persona|
          before = snapshot
          as(persona)

          expect(ask(:post, "/admin/#{controller}/fulfill_selected", params: { ids: ids })).to be_admin_denied
          expect(snapshot).to eq(before)
          reset!
        end
      end
    end

    it '/admin/orders/unclaim_selected is refused to every theater user' do
      AuthorizationMatrix::PRODUCERS.each do |persona|
        as(persona)

        expect(ask(:post, '/admin/orders/unclaim_selected', params: { ids: [world.ticket_order_b.id] }))
          .to be_admin_denied
        reset!
      end
    end
  end

  describe 'the order lists' do
    columns = %w[id code name seats status visits total description order_id]

    def listed_ids
      response.parsed_body.fetch('data').map { |row| row.fetch('DT_RowId').to_s[/\d+/].to_i }
    end

    define_method(:table_params) do |searches = {}, global = ''|
      { draw: '1', start: '0', length: '100',
        order: { '0' => { column: '0', dir: 'asc' } }, search: { value: global, regex: 'false' },
        columns: columns.each_with_index.to_h do |name, index|
          [index.to_s, { data: name, name: '', searchable: (index < 5).to_s, orderable: 'true',
                         search: { value: searches.fetch(name, ''), regex: 'false' } }]
        end }
    end

    own = {
      producer_own: %i[ticket_order_a donation_order_a],
      producer_other: %i[ticket_order_b donation_order_b],
      producer_default: %i[ticket_order_default donation_order_default],
      producer_resident_own: %i[ticket_order_a donation_order_a],
      producer_multi: %i[ticket_order_a donation_order_a],
      producer_copro: []
    }

    %w[/admin/orders.json /admin/ticket_orders.json /admin/donation_orders.json].each do |path|
      own.each do |persona, keys|
        it "#{path} holds #{persona}'s own ticket and donation orders and nothing else" do
          as(persona)
          get path, params: table_params

          expect(response).to have_http_status(:ok)
          expect(listed_ids).to match_array(world.ids(keys))
          expect(response.parsed_body.fetch('recordsTotal')).to eq(keys.size)
        end
      end
    end

    it 'find nothing of another theater whatever is searched for' do
      as(:producer_own)
      b = world.ticket_order_b
      searches = [
        [{ 'id' => b.id.to_s }], [{ 'name' => world.patron_order_b.last_name }],
        [{ 'name' => world.patron_donor_b.last_name }], [{ 'code' => world.performance_b.performance_code }],
        [{ 'code' => 'flexpass' }], [{ 'code' => 'membership' }], [{ 'code' => 'member' }],
        [{ 'status' => Order::PROCESSED, 'code' => 'donation' }], [{}, world.patron_order_b.last_name],
        [{}, b.id.to_s], [{}, 'Matrix'], [{ 'status' => OrdersDatatable::NEEDS_REVIEW }]
      ]
      allowed = world.ids(%i[ticket_order_a donation_order_a])

      searches.each do |columns_search, global|
        get '/admin/orders.json', params: table_params(columns_search, global.to_s)

        expect(response).to have_http_status(:ok), columns_search.inspect
        expect(listed_ids - allowed).to be_empty, "#{columns_search.inspect} #{global}"
        expect(response.body).not_to include(world.patron_order_b.last_name, world.patron_donor_b.last_name)
      end
    end

    it 'cannot be paged past the orders the user may see' do
      as(:producer_own)
      get '/admin/orders.json', params: table_params.merge(start: '0', length: '-1')

      expect(listed_ids - world.ids(%i[ticket_order_a donation_order_a])).to be_empty
    end

    it 'show staff every order, pass and membership orders included' do
      AuthorizationMatrix::STAFF.each do |persona|
        as(persona)
        get '/admin/orders.json', params: table_params

        expect(listed_ids).to match_array(Order.pluck(:id))
        reset!
      end
    end

    it "count a patron's visits at the user's own theaters only, and at every theater for staff" do
      shared = world.patron_order_a
      FactoryBot.create(:ticket_order, :for_a_single_ticket, :paid_with_cash,
                        performance: world.performance_b, address: shared)
      visits = lambda do
        rows = response.parsed_body.fetch('data')
        rows.find { |row| row.fetch('DT_RowId').to_s[/\d+/].to_i == world.ticket_order_a.id }.fetch('visits')
      end

      as(:producer_own)
      get '/admin/orders.json', params: table_params
      expect(visits.call.to_s).to eq('1')

      reset!
      as(:box_office)
      get '/admin/orders.json', params: table_params
      expect(visits.call.to_s).to eq('2')
    end

    it "show a patron's history without the orders placed with another theater" do
      shared = world.patron_order_a
      other = FactoryBot.create(:ticket_order, :for_a_single_ticket, :paid_with_cash,
                                performance: world.performance_b, address: shared)
      pass = FactoryBot.create(:flex_pass_order, flex_pass_offer: world.offer_house, address: shared)

      history = ->(persona) { AddressesOrdersDatatable.new({}, current_user: world.user(persona), address: shared) }
      ids = ->(persona) { history.call(persona).send(:get_raw_records).pluck(:id) }

      expect(ids.call(:producer_own)).to eq([world.ticket_order_a.id])
      expect(ids.call(:producer_other)).to eq([other.id])
      expect(ids.call(:box_office)).to contain_exactly(world.ticket_order_a.id, other.id, pass.id)
    end
  end

  describe 'a donation' do
    it 'credited to a theater is read by that theater\'s users and by no other theater user' do
      order = world.donation_order_a
      readers = AuthorizationMatrix::PRODUCERS.select { |persona| world.ability(persona).can?(:read, order) }

      expect(readers).to contain_exactly(:producer_own, :producer_resident_own, :producer_multi)
      AuthorizationMatrix::PRODUCERS.each do |persona|
        as(persona)
        outcome = ask(:get, "/admin/donation_orders/#{order.id}")

        expect(outcome).to readers.include?(persona) ? be_authorized : be_admin_denied
        expect(response.body).to include(world.patron_donor_a.last_name) if readers.include?(persona)
        reset!
      end
    end

    it 'credited to no theater is read by staff alone' do
      order = record(:donation_order_unowned)

      expect(order.reload.theater_id).to be_nil
      AuthorizationMatrix::PRODUCERS.each do |persona|
        expect(world.ability(persona).can?(:read, order)).to be(false), persona.to_s
        expect(Order.allowed_for(world.user(persona)).where(id: order.id)).to be_empty
      end
      AuthorizationMatrix::STAFF.each do |persona|
        as(persona)
        expect(ask(:get, "/admin/donation_orders/#{order.id}")).to be_authorized
        reset!
      end
    end

    it 'cannot be entered, changed or cancelled by a theater user, for their own theater either' do
      order = world.donation_order_a
      before = snapshot
      as(:producer_own)

      expect(ask(:get, '/admin/donation_orders/new')).to be_admin_denied
      expect(ask(:post, '/admin/donation_orders', params: { donation_order: { notes: 'x' } })).to be_admin_denied
      expect(ask(:get, "/admin/donation_orders/#{order.id}/edit")).to be_admin_denied
      expect(ask(:patch, "/admin/donation_orders/#{order.id}", params: { donation_order: { notes: 'x' } }))
        .to be_admin_denied
      expect(ask(:post, "/admin/donation_orders/#{order.id}/cancel")).to be_admin_denied
      expect(snapshot).to eq(before)
    end
  end

  describe 'productions and performances' do
    def production_table(path)
      get path, params: { draw: '1', start: '0', length: '100' }
      expect(response).to have_http_status(:ok)
      response.body
    end

    it "lists a theater user's own productions on the all-productions table" do
      as(:producer_own)
      body = production_table('/admin/productions.json')

      expect(body).to include(world.production_a.name)
      expect(body).not_to include(world.production_b.name, world.production_default.name, world.production_c.name)
    end

    it 'lists the productions of each of a theater user\'s theaters' do
      as(:producer_multi)
      body = production_table('/admin/productions.json')

      expect(body).to include(world.production_a.name, world.production_c.name)
      expect(body).not_to include(world.production_b.name)
    end

    it "offers only the user's own productions and performances to the order form's lookups" do
      as(:producer_own)
      get '/admin/ticket_orders/autocomplete_production_production_code', params: { term: 'MX' }
      expect(response.parsed_body.pluck('id')).to eq([world.production_a.id])

      get '/admin/ticket_orders/autocomplete_performance_performance_code',
          params: { production_id: world.production_a.id, term: '' }
      expect(response.parsed_body.pluck('id')).to eq([world.performance_a.id])

      expect(ask(:get, '/admin/ticket_orders/autocomplete_performance_performance_code',
                 params: { production_id: world.production_b.id, term: '' })).to be_admin_denied

      get '/admin/ticket_orders/autocomplete_ticket_line_item_ticket_class_code',
          params: { performance_code: world.performance_b.performance_code, term: '' }
      expect(response.parsed_body).to eq([])
    end

    it "offers only the user's own productions to the production pickers" do
      as(:producer_own)
      %w[reports analysis imports].each do |scope|
        get '/admin/productions/search', params: { q: 'Matrix', scope: scope }
        next if response.status == 400

        expect(response.body).not_to include(world.production_b.name), scope
      end
    end

    it "starts an order for the user's own production and not for another theater's" do
      as(:producer_own)

      expect(ask(:post, '/admin/ticket_orders/new_for_production',
                 params: { new_production_id: world.production_a.id })).to be_authorized
      expect(response.body).to include(world.production_a.name)
      expect(ask(:post, '/admin/ticket_orders/new_for_production',
                 params: { new_production_id: world.production_b.id })).to be_admin_denied
    end

    it "shows a theater user their own theater's performance and seating, and lets them change neither" do
      as(:producer_own)
      before = snapshot
      production = "/admin/theaters/#{world.theater_a.id}/productions/#{world.production_a.id}"
      performance = "#{production}/performances/#{world.performance_a.id}"

      expect(ask(:get, production)).to be_authorized
      expect(ask(:get, performance)).to be_authorized
      expect(ask(:get, "/admin/performances/#{world.performance_a.id}/seating_quickview")).to be_authorized
      expect(ask(:get, "#{performance}/edit")).to be_admin_denied
      expect(ask(:patch, performance, params: { performance: { status: 'Cancelled' } })).to be_admin_denied
      expect(ask(:delete, performance)).to be_admin_denied
      expect(ask(:get, "#{performance}/duplicate")).to be_admin_denied
      expect(ask(:post, "#{performance}/release_held_seats")).to be_admin_denied
      expect(ask(:post, "#{performance}/send_broadcast", params: { subject: 's', body: 'b' })).to be_admin_denied
      expect(ask(:patch, production, params: { production: { name: 'Renamed' } })).to be_admin_denied
      expect(ask(:delete, production)).to be_admin_denied
      expect(snapshot).to eq(before)
    end

    it "refuses a performance of another theater named under the user's own theater and production" do
      as(:producer_own)
      base = "/admin/theaters/#{world.theater_a.id}/productions/#{world.production_a.id}/performances"

      ["#{base}/#{world.performance_b.id}", "#{base}/#{world.performance_b.id}.xml",
       "#{base}/#{world.performance_b.id}/edit"].each do |path|
        expect(ask(:get, path)).to be_admin_denied, path
        expect(response.body).not_to include(world.performance_b.performance_code)
      end
    end
  end
end
