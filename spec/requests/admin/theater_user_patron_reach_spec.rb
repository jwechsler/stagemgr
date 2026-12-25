require 'rails_helper'
require Rails.root.join('spec/support/authorization_matrix')

# How a theater user comes to reach a patron (an order at one of their
# theaters, or a tag belonging to one of them), and that nothing sent to the
# patron list, the order-entry lookup or a patron's own address gets past
# that: search terms, column filters, sorting, paging, extra parameters and
# ids typed into the address bar.
RSpec.describe 'Theater user patron reach', :authz, type: :request do
  include RequestLogin
  include AuthorizationMatrix::RequestHelpers

  before(:all) do
    @world = AuthorizationMatrix::World.build
    @world.patron_unrelated.update_columns(email: 'unrelated.patron@example.com', phone: '555-0199',
                                           line1: '9 Elsewhere Road', city: 'Faraway', zipcode: '60699')
    @world.patron_order_b.update_columns(email: 'ticket.b@example.com')
  end
  after(:all) { DatabaseCleaner.clean_with(:deletion) }

  let(:world) { @world }
  let(:own_ids) { world.ids(%i[patron_order_a patron_donor_a patron_tag_a]) }
  let(:stranger) { world.patron_unrelated }
  # Nothing of these may appear in anything a user of theater A is sent.
  let(:out_of_reach) do
    ['Matrix Unrelated', 'unrelated.patron@example.com', '555-0199', '9 Elsewhere Road', 'Matrix Ticketb',
     'ticket.b@example.com', 'Matrix Donorb', 'Matrix Linked', 'Matrix Passholder', 'Matrix Ticketdefault']
  end

  before { allow(Resque).to receive(:enqueue) }

  def as(persona_or_user)
    user = persona_or_user.is_a?(User) ? persona_or_user : world.user(persona_or_user)
    @theater_a_only = user == world.user(:producer_own)
    log_in(user)
    raise "could not log in as #{persona_or_user}" unless response.redirect?
  end

  def table_columns(searches = {}, searchable: {})
    %w[id full_name email visits description].each_with_index.to_h do |column, i|
      [i.to_s, { data: column, name: '', searchable: searchable.fetch(column, i.between?(1, 2)).to_s,
                 orderable: 'true', search: { value: searches.fetch(column, ''), regex: 'false' } }]
    end
  end

  def table_params(search: '', start: 0, length: 25, columns: table_columns, order: nil, **extra)
    { draw: '1', start: start.to_s, length: length.to_s, columns: columns,
      order: order || { '0' => { column: '1', dir: 'asc' } }, search: { value: search, regex: 'false' } }.merge(extra)
  end

  # The patron list's answer to a request, whatever came back: the ids in it
  # (none when the request failed) after checking the body names nobody out
  # of reach.
  def listed_ids(**)
    outcome = matrix_request(:get, '/admin/addresses.json', params: table_params(**))
    body = outcome.raised ? '' : response.body
    expect(body).not_to include(*out_of_reach) if @theater_a_only
    return [] if outcome.raised || !response.successful?

    response.parsed_body.fetch('data').map { |row| row['id'].to_i }
  end

  def lookup_ids(term, **extra)
    outcome = matrix_request(:get, '/admin/addresses/autocomplete_address', params: { term: term }.merge(extra))
    body = outcome.raised ? '' : response.body
    expect(body).not_to include(*out_of_reach) if @theater_a_only
    return [] if outcome.raised || !response.successful?

    response.parsed_body.pluck('id')
  end

  def reaches?(user, patron)
    as(user)
    in_reach?(patron)
  end

  # For whoever is logged in: the patron page, the list and the lookup agree.
  def in_reach?(patron)
    get '/login' # shows, and so clears, the notice left by a refusal
    shown = matrix_request(:get, "/admin/addresses/#{patron.id}").authorized?
    listed = listed_ids.include?(patron.id)
    looked_up = lookup_ids(patron.full_name).include?(patron.id)
    raise "show #{shown}, list #{listed}, lookup #{looked_up} disagree" unless [shown, listed, looked_up].uniq.size == 1

    shown
  end

  def patron(last_name)
    FactoryBot.create(:address, first_name: 'Reach', last_name: last_name, full_name: "Reach #{last_name}",
                                email: "reach.#{last_name.downcase}@example.com")
  end

  describe 'how a patron comes into reach' do
    let(:user_a) { world.user(:producer_own) }
    let(:user_b) { world.user(:producer_other) }

    it 'is by a ticket order at one of their theaters' do
      buyer = patron('Buyer')
      expect(reaches?(user_a, buyer)).to be(false)

      FactoryBot.create(:ticket_order, :for_a_single_ticket, :paid_with_cash,
                        performance: world.performance_a, address: buyer)

      expect(reaches?(user_a, buyer)).to be(true)
      expect(reaches?(user_b, buyer)).to be(false)
    end

    it 'is by a donation credited to one of their theaters' do
      donor = patron('Giver')
      FactoryBot.create(:donation_order, theater: world.theater_a, status: Order::PROCESSED, address: donor)

      expect(reaches?(user_a, donor)).to be(true)
      expect(reaches?(user_b, donor)).to be(false)
    end

    it 'is by a tag belonging to one of their theaters, and ends when the tag goes' do
      tagged = patron('Listed')
      tag = AddressTag.create!(address: tagged, theater: world.theater_a, tag_label: 'Reach List', tag_value: 'yes')

      expect(reaches?(user_a, tagged)).to be(true)
      expect(reaches?(user_b, tagged)).to be(false)

      tag.destroy
      expect(reaches?(user_a, tagged)).to be(false)
    end

    it "is not by another theater's order or tag, a tag with no theater, or nothing at all" do
      elsewhere = patron('Elsewhere')
      FactoryBot.create(:donation_order, theater: world.theater_b, status: Order::PROCESSED, address: elsewhere)
      AddressTag.create!(address: elsewhere, theater: world.theater_b, tag_label: 'Reach List', tag_value: 'yes')
      AddressTag.create!(address: elsewhere, theater: nil, tag_label: 'Reach Housewide', tag_value: 'yes')
      nobody = patron('Nobody')

      expect(reaches?(user_a, elsewhere)).to be(false)
      expect(reaches?(user_a, nobody)).to be(false)
      expect(reaches?(user_b, elsewhere)).to be(true)
    end

    it 'is not by a donation with no theater or by holding a pass or membership' do
      giver = patron('Housegiver')
      FactoryBot.create(:donation_order, theater: nil, status: Order::PROCESSED, address: giver)
      member = patron('Member')
      FactoryBot.create(:membership_order, address: member)

      AuthorizationMatrix::PRODUCERS.each do |persona|
        as(persona)
        expect(in_reach?(giver)).to be(false), persona.to_s
        expect(in_reach?(member)).to be(false), persona.to_s
        expect(in_reach?(world.patron_pass_holder)).to be(false), persona.to_s
      end
    end

    it 'covers every theater of a user with several, and nobody for a user with none' do
      at_c = patron('Atc')
      AddressTag.create!(address: at_c, theater: world.theater_c, tag_label: 'Reach List', tag_value: 'yes')
      without_theaters = FactoryBot.create(:user, :producer, theaters: [])

      expect(reaches?(world.user(:producer_multi), at_c)).to be(true)
      expect(reaches?(world.user(:producer_multi), world.patron_order_a)).to be(true)
      expect(reaches?(user_a, at_c)).to be(false)

      as(without_theaters)
      expect(listed_ids(length: -1)).to be_empty
      expect(lookup_ids('Matrix')).to be_empty
      expect(lookup_ids('Reach')).to be_empty
      expect(matrix_request(:get, "/admin/addresses/#{world.patron_order_a.id}")).to be_admin_denied
    end

    it 'still counts a theater that has been made inactive' do
      world.theater_a.update_columns(status: 'Inactive')

      expect(reaches?(user_a, world.patron_order_a)).to be(true)
    ensure
      world.theater_a.update_columns(status: Theater::ACTIVE)
    end
  end

  describe 'the patron list, asked in ways the page does not ask' do
    before { as(:producer_own) }

    it 'answers a search term with wildcards or quotes from within reach' do
      ['%', '_', '%%', '%Unrelated', '_atrix Unrelated', 'Matrix%', "' OR 1=1 -- ", "') OR ('1'='1", '" OR ""="',
       "Matrix' OR addresses.id > 0 -- ", '\\', 'unrelated.patron@example.com', 'unrelated', 'Unrelated Matrix',
       stranger.id.to_s].each do |term|
        expect(listed_ids(search: term, length: -1) - own_ids).to be_empty, term
      end
    end

    it 'answers a filter on any one column from within reach' do
      filters = [{ 'full_name' => 'Matrix Unrelated' }, { 'full_name' => 'Unrelated' }, { 'full_name' => '%' },
                 { 'email' => 'unrelated.patron' }, { 'email' => '%' }, { 'email' => 'ticket.b' },
                 { 'id' => stranger.id.to_s }, { 'description' => 'Unrelated' }, { 'visits' => '0' }]
      filters.each do |filter|
        all_searchable = { 'id' => true, 'visits' => true, 'description' => true }
        expect(listed_ids(columns: table_columns(filter, searchable: all_searchable), length: -1) - own_ids)
          .to be_empty, filter.inspect
      end
    end

    it 'treats a search marked as a regular expression as any other' do
      params = table_params(length: -1).merge(search: { value: 'Unrelated|Ticketb|.*', regex: 'true' })
      outcome = matrix_request(:get, '/admin/addresses.json', params: params)

      expect(outcome.raised ? '' : response.body).not_to include(*out_of_reach)
    end

    it 'sorts and pages within reach whatever column, direction, start or length is sent' do
      orders = [{ '0' => { column: '0', dir: 'desc' } }, { '0' => { column: '2', dir: 'asc' } },
                { '0' => { column: '3', dir: 'asc' } }, { '0' => { column: '4', dir: 'desc' } },
                { '0' => { column: '99', dir: 'asc' } }, { '0' => { column: '-1', dir: 'asc' } },
                { '0' => { column: '1', dir: 'asc, (select 1)' } },
                { '0' => { column: '1 union select 1', dir: 'asc' } },
                { '0' => { column: '1', dir: 'asc' }, '1' => { column: '0', dir: 'desc' } }]
      orders.each do |order|
        expect(listed_ids(order: order, length: -1) - own_ids).to be_empty, order.inspect
      end

      pages = [{ start: -5 }, { start: 0, length: 0 }, { start: 1, length: 1 }, { start: 2, length: 1_000_000 },
               { start: own_ids.size, length: -1 }, { start: 10_000 }, { start: 0, length: '25; select 1' }]
      pages.each do |page|
        expect(listed_ids(**page) - own_ids).to be_empty, page.inspect
      end
      first = listed_ids(start: 0, length: 2)
      rest = listed_ids(start: 2, length: 2)
      expect(first.size).to eq(2)
      expect(first + rest).to match_array(own_ids)
    end

    it 'takes no notice of parameters naming another patron, theater or user' do
      extras = [{ id: stranger.id }, { ids: [stranger.id] }, { address_id: stranger.id },
                { theater_id: world.theater_b.id }, { theater_ids: [world.theater_b.id] },
                { user_id: world.user(:box_office).id }, { current_user: world.user(:box_office).id },
                { scope: 'all' }, { all: '1' }, { address: { id: stranger.id } }]
      extras.each do |extra|
        expect(listed_ids(length: -1, **extra)).to match_array(own_ids), extra.inspect
      end
    end

    it 'reports totals that count the reachable patrons only' do
      get '/admin/addresses.json', params: table_params(search: 'Unrelated')
      expect(response.parsed_body).to include('recordsTotal' => own_ids.size, 'recordsFiltered' => 0)

      get '/admin/addresses.json', params: table_params(length: 1)
      expect(response.parsed_body).to include('recordsTotal' => own_ids.size, 'recordsFiltered' => own_ids.size)
    end

    it 'has no other format that lists patrons' do
      %w[xml csv js].each do |format|
        outcome = matrix_request(:get, "/admin/addresses.#{format}", params: table_params(length: -1))

        expect(outcome.raised ? '' : response.body).not_to include(*out_of_reach), format
        expect(outcome.raised ? '' : response.body).not_to include('Matrix Ticketa'), format
      end
    end
  end

  describe 'the order-entry lookup, asked in ways the page does not ask' do
    before { as(:producer_own) }

    it 'answers any term from within reach' do
      ['%', '_', '% %', '%Unrelated', 'Matrix %', '% Unrelated', '_atrix _nrelated', 'Unrelated, Matrix',
       'Unrelated Matrix', 'Mr. Matrix Unrelated', 'Matrix Unrelated Jr.', 'matrix unrelated', 'MATRIX', 'M', '',
       "' OR 1=1 -- ", "Matrix' OR '1'='1", "x') OR (1=1", '\\', 'unrelated.patron@example.com', '555-0199',
       stranger.id.to_s].each do |term|
        expect(lookup_ids(term) - own_ids).to be_empty, term.inspect
      end
    end

    it 'answers a request with no term, or with a term that is not text, with nobody out of reach' do
      [{}, { term: nil }, { term: ['Matrix'] }, { term: { a: 'Matrix' } }].each do |params|
        outcome = matrix_request(:get, '/admin/addresses/autocomplete_address', params: params)

        expect(outcome.raised ? '' : response.body).not_to include(*out_of_reach), params.inspect
      end
    end

    it 'takes no notice of parameters naming another patron or theater' do
      [{ id: stranger.id }, { address_id: stranger.id }, { theater_id: world.theater_b.id },
       { limit: 1000 }, { all: '1' }].each do |extra|
        expect(lookup_ids('Matrix', **extra)).to match_array(own_ids), extra.inspect
      end
    end

    it 'has the same patrons for a user of the other theater as their list has' do
      as(:producer_other)

      expect(lookup_ids('Matrix')).to match_array(world.ids(%i[patron_order_b patron_donor_b]))
    end
  end

  describe 'a patron out of reach, asked for by id' do
    let(:before_state) { stranger.reload.attributes }

    it 'is refused on every address of the patron, for every theater user who does not reach them' do
      id = stranger.id
      change = { address: { phone: '555-0111', full_name: 'Renamed Person', email: 'renamed@example.com' } }
      requests = [[:get, "/admin/addresses/#{id}"], [:get, "/admin/addresses/#{id}/edit"],
                  [:patch, "/admin/addresses/#{id}", change], [:put, "/admin/addresses/#{id}", change],
                  [:patch, "/admin/addresses/#{id}", {}],
                  [:delete, "/admin/addresses/#{id}"], [:post, "/admin/addresses/#{id}/lgl_sync"]]
      state = before_state

      AuthorizationMatrix::PRODUCERS.each do |persona|
        as(persona)
        requests.each do |verb, path, params|
          get '/login' # shows, and so clears, the notice left by a refusal
          outcome = matrix_request(verb, path, params: params || {})

          expect(outcome).to be_admin_denied, "#{persona} #{verb} #{path}"
          expect(response.body).not_to include(*out_of_reach)
        end
      end
      expect(stranger.reload.attributes).to eq(state)
      expect(Resque).not_to have_received(:enqueue)
    end

    it 'gives away none of their orders through the order-history table' do
      as(:producer_own)
      params = { draw: '1', start: '0', length: '-1' }

      [stranger, world.patron_order_b, world.patron_pass_holder].each do |patron|
        outcome = matrix_request(:get, "/admin/addresses/#{patron.id}.json", params: params)

        expect(outcome).not_to be_authorized, patron.full_name
        expect(response.body).not_to include('"data"')
      end
    end

    it 'cannot be told from a patron who does not exist' do
      as(:producer_own)
      signatures = [stranger.id, AuthorizationMatrix::MISSING_ID].map do |id|
        get '/login'
        matrix_request(:get, "/admin/addresses/#{id}").signature
      end

      expect(signatures.uniq.size).to eq(1)
    end

    it 'is not reached by naming their id, or one of their tags, while saving a reachable patron' do
      as(:producer_own)
      reachable = world.patron_tag_a
      tag = AddressTag.create!(address: stranger, theater: world.theater_b, tag_label: 'Reach Elsewhere',
                               tag_value: 'kept')
      state = before_state

      matrix_request(:patch, "/admin/addresses/#{reachable.id}",
                     params: { id: stranger.id, address: { id: stranger.id, phone: '555-0122' } })
      matrix_request(:patch, "/admin/addresses/#{reachable.id}",
                     params: { address: { address_tags_attributes: { '0' => { id: tag.id, tag_value: 'changed',
                                                                              _destroy: '1' } } } })

      expect(stranger.reload.attributes).to eq(state)
      expect(tag.reload).to have_attributes(address_id: stranger.id, tag_value: 'kept')
    end
  end

  describe 'a patron in reach who is also a patron elsewhere' do
    let(:shared) { patron('Shared') }
    let!(:order_at_a) do
      FactoryBot.create(:ticket_order, :for_a_single_ticket, :paid_with_cash,
                        performance: world.performance_a, address: shared)
    end
    let!(:order_at_b) do
      FactoryBot.create(:ticket_order, :for_a_single_ticket, :paid_with_cash,
                        performance: world.performance_b, address: shared)
    end
    let!(:gift_at_b) do
      FactoryBot.create(:donation_order, theater: world.theater_b, status: Order::PROCESSED, address: shared)
    end

    def history(patron, **extra)
      get "/admin/addresses/#{patron.id}.json", params: { draw: '1', start: '0', length: '-1' }.merge(extra)
      response.parsed_body.fetch('data').map { |row| row['DT_RowId'].to_i }
    end

    it 'shows a theater user the orders at their own theaters, however the table is asked' do
      as(:producer_own)
      expect(history(shared)).to eq([order_at_a.id])
      expect(history(shared, search: { value: order_at_b.id.to_s, regex: 'false' })).not_to include(order_at_b.id)
      expect(history(shared, theater_id: world.theater_b.id, address_id: stranger.id)).to eq([order_at_a.id])

      as(:producer_other)
      expect(history(shared)).to match_array([order_at_b.id, gift_at_b.id])

      as(:box_office)
      expect(history(shared)).to match_array([order_at_a.id, order_at_b.id, gift_at_b.id])
    end

    it "names on the patron page the productions of the user's own theaters only" do
      shared.productions << [world.production_a, world.production_b]

      as(:producer_own)
      get "/admin/addresses/#{shared.id}"
      expect(response.body).to include(world.production_a.name)
      expect(response.body).not_to include(world.production_b.name)

      as(:box_office)
      get "/admin/addresses/#{shared.id}"
      expect(response.body).to include(world.production_a.name, world.production_b.name)
    end

    it "counts in the list the visits to the user's own theaters only" do
      as(:producer_own)
      get '/admin/addresses.json', params: table_params(search: 'Reach Shared')
      own_visits = response.parsed_body.fetch('data').first.fetch('visits')

      as(:box_office)
      get '/admin/addresses.json', params: table_params(search: 'Reach Shared')
      all_visits = response.parsed_body.fetch('data').first.fetch('visits')

      expect(own_visits.to_i).to be < all_visits.to_i
    end
  end

  describe 'editing a patron in reach' do
    it 'opens the form and saves name, contact details and address for each kind of reach' do
      { producer_own: %i[patron_order_a patron_donor_a patron_tag_a], producer_other: %i[patron_order_b],
        producer_default: %i[patron_order_default patron_lgl], producer_multi: %i[patron_tag_a] }
        .each do |persona, keys|
        as(persona)
        keys.each do |key|
          record = world[key]
          expect(matrix_request(:get, "/admin/addresses/#{record.id}/edit")).to be_authorized, "#{persona} #{key}"
          expect(response.body).to include(record.full_name)

          change = { address: { phone: '555-0177', line1: '12 Stage Door Lane', city: 'Chicago', state: 'IL',
                                zipcode: '60657' } }
          outcome = matrix_request(:patch, "/admin/addresses/#{record.id}", params: change)

          expect(outcome).to be_authorized, "#{persona} #{key}"
          expect(response).to redirect_to("/admin/addresses/#{record.id}")
          expect(record.reload).to have_attributes(phone: '555-0177', line1: '12 Stage Door Lane', zipcode: '60657')
        end
      end
    end

    it 'leaves the patron in reach, and on a page that opens, after a change of name and email' do
      as(:producer_own)
      record = patron('Renamable')
      AddressTag.create!(address: record, theater: world.theater_a, tag_label: 'Reach List', tag_value: 'yes')

      outcome = matrix_request(:patch, "/admin/addresses/#{record.id}",
                               params: { address: { full_name: 'Reach Renamed', email: 'reach.renamed@example.com' } })

      expect(outcome).to be_authorized
      expect(matrix_request(:get, "/admin/addresses/#{record.id}")).to be_authorized
      expect(response.body).to include('Reach Renamed', 'reach.renamed@example.com')
      expect(lookup_ids('Reach Renamed')).to eq([record.id])
    end
  end

  describe 'a theater user placing an order' do
    def place_order(buyer, **order)
      ticket_class = world.ticket_class_a
      matrix_request(:post, '/admin/ticket_orders', params: {
                       submit_action: 'Place Order', uuid: SecureRandom.uuid, production_id: world.production_a.id,
                       ticket_order: {
                         performance_code: world.performance_a.performance_code,
                         payment_type_id: world.ticket_order_a.payment_type.id,
                         address_attributes: buyer,
                         ticket_line_items_attributes: {
                           '0' => { ticket_class_id: ticket_class.id, ticket_class_code: ticket_class.class_code,
                                    ticket_count: 1 }
                         }
                       }.merge(order)
                     })
    end

    it 'opens the order form, which carries the patron lookup' do
      as(:producer_own)

      outcome = matrix_request(:post, '/admin/ticket_orders/new_for_production',
                               params: { new_production_id: world.production_a.id })

      expect(outcome).to be_authorized
      expect(response.body).to include('/admin/addresses/autocomplete_address')
    end

    it 'looks up one of their patrons and gets the details the form fills in' do
      as(:producer_own)
      world.patron_order_a.update_columns(email: 'ticket.a@example.com', phone: '555-0150', line1: '1 Main St',
                                          city: 'Chicago', state: 'IL', zipcode: '60601')

      get '/admin/addresses/autocomplete_address', params: { term: 'Matrix Ticketa' }

      expect(response.parsed_body.first).to include(
        'id' => world.patron_order_a.id, 'full_name' => 'Matrix Ticketa', 'email' => 'ticket.a@example.com',
        'phone' => '555-0150', 'line1' => '1 Main St', 'city' => 'Chicago', 'state' => 'IL', 'zipcode' => '60601'
      )
    end

    it 'creates a patron nobody had before, who is then theirs to find, open and edit' do
      as(:producer_own)

      expect do
        expect(place_order({ full_name: 'Reach Walkup', email: 'reach.walkup@example.com', phone: '555-0160' }))
          .to be_authorized
      end.to change(Address, :count).by(1).and change(TicketOrder, :count).by(1)

      buyer = Address.find_by!(email: 'reach.walkup@example.com')
      expect(TicketOrder.order(:id).last).to have_attributes(address_id: buyer.id, theater_id: world.theater_a.id)
      expect(listed_ids(search: 'Reach Walkup')).to eq([buyer.id])
      expect(lookup_ids('Reach Walkup')).to eq([buyer.id])
      expect(matrix_request(:get, "/admin/addresses/#{buyer.id}/edit")).to be_authorized
      expect(matrix_request(:patch, "/admin/addresses/#{buyer.id}", params: { address: { phone: '555-0161' } }))
        .to be_authorized
      expect(buyer.reload.phone).to eq('555-0161')

      as(:producer_other)
      expect(lookup_ids('Reach Walkup')).to be_empty
      expect(matrix_request(:get, "/admin/addresses/#{buyer.id}")).to be_admin_denied
    end

    it 'cannot attach the order to an existing patron by sending their id' do
      as(:producer_own)
      state = stranger.reload.attributes

      place_order({ id: stranger.id, full_name: 'Reach Smuggled', email: 'reach.smuggled@example.com' })
      place_order({ full_name: 'Reach Smuggled Two', email: 'reach.smuggled2@example.com' },
                  address_id: stranger.id)

      expect(stranger.reload.attributes).to eq(state)
      expect(Order.where(address_id: stranger.id)).to be_empty
      expect(matrix_request(:get, "/admin/addresses/#{stranger.id}")).to be_admin_denied
    end
  end

  describe 'staff' do
    it 'list, search, look up, open, edit and save any patron as before' do
      AuthorizationMatrix::STAFF.each do |persona|
        as(persona)
        get '/admin/addresses.json', params: table_params(length: -1)
        expect(response.parsed_body.fetch('data').size).to eq(Address.count), persona.to_s
        get '/admin/addresses.json', params: table_params(search: 'unrelated.patron')
        expect(response.parsed_body.fetch('data').map { |row| row['id'].to_i }).to eq([stranger.id]), persona.to_s

        get '/admin/addresses/autocomplete_address', params: { term: 'Matrix Unrelated' }
        expect(response.parsed_body.first).to include('id' => stranger.id, 'email' => 'unrelated.patron@example.com')

        expect(matrix_request(:get, "/admin/addresses/#{stranger.id}")).to be_authorized
        expect(matrix_request(:get, "/admin/addresses/#{stranger.id}/edit")).to be_authorized
        expect(matrix_request(:patch, "/admin/addresses/#{stranger.id}", params: { address: { line2: persona.to_s } }))
          .to be_authorized
        expect(stranger.reload.line2).to eq(persona.to_s)
      end
    end
  end
end
