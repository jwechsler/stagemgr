require 'rails_helper'
require Rails.root.join('spec/support/authorization_matrix')

# A theater user's patrons are the people with an order at one of their
# theaters or a tag belonging to one of them. The request matrix asks about
# each patron address once; these examples cover what the patron list and the
# order-entry lookups hold, what the patron page offers, and where a patron
# may be created.
RSpec.describe 'Theater user patrons', :authz, type: :request do
  include RequestLogin
  include AuthorizationMatrix::RequestHelpers

  before(:all) { @world = AuthorizationMatrix::World.build }
  after(:all) { DatabaseCleaner.clean_with(:deletion) }

  let(:world) { @world }

  # The patrons each theater-user persona reaches.
  let(:reach) do
    own = %i[patron_order_a patron_donor_a patron_tag_a]
    { producer_own: own, producer_resident_own: own, producer_multi: own,
      producer_other: %i[patron_order_b patron_donor_b],
      producer_default: %i[patron_order_default patron_donor_default patron_lgl],
      producer_copro: [] }
  end

  before { allow(Resque).to receive(:enqueue) }

  def as(persona)
    log_in(world.user(persona))
    raise "could not log in as #{persona}" unless response.redirect?
  end

  def ask(persona, verb, path, **)
    as(persona)
    matrix_request(verb, path, **)
  end

  # The patron table's request, as the page sends it.
  def table_params(search: '', start: 0, length: 25)
    columns = %w[id full_name email visits description].each_with_index.to_h do |column, i|
      [i.to_s, { data: column, name: '', searchable: (i.between?(1, 2) ? 'true' : 'false'), orderable: 'true',
                 search: { value: '', regex: 'false' } }]
    end
    { draw: '1', start: start.to_s, length: length.to_s, columns: columns,
      order: { '0' => { column: '1', dir: 'asc' } }, search: { value: search, regex: 'false' } }
  end

  def listed(persona, **)
    as(persona)
    get '/admin/addresses.json', params: table_params(**)
    response.parsed_body
  end

  def listed_ids(persona, **)
    listed(persona, **).fetch('data').map { |row| row['id'].to_i }
  end

  def lookup(persona, term)
    as(persona)
    get '/admin/addresses/autocomplete_address', params: { term: term }
    response.parsed_body
  end

  describe 'the patron list' do
    it "holds each theater user's own patrons and nobody else" do
      reach.each do |persona, patrons|
        expect(listed_ids(persona)).to match_array(world.ids(patrons)), persona.to_s
      end
    end

    it 'holds every patron for staff' do
      AuthorizationMatrix::STAFF.each do |persona|
        expect(listed(persona, length: 100).fetch('recordsTotal')).to eq(Address.count)
      end
    end

    it 'cannot be paged past them' do
      own = world.ids(reach.fetch(:producer_own))

      expect(listed_ids(:producer_own, length: -1)).to match_array(own)
      expect(listed_ids(:producer_own, length: 100_000)).to match_array(own)
      expect(listed_ids(:producer_own, start: own.size)).to be_empty
      expect(listed(:producer_own)).to include('recordsTotal' => own.size, 'recordsFiltered' => own.size)
    end

    it 'cannot be searched past them, by name or by email' do
      stranger = world.patron_unrelated
      stranger.update_columns(email: 'unrelated.patron@example.com')

      ['Matrix Unrelated', 'Unrelated', 'unrelated.patron', 'Matrix Ticketb', 'Matrix Linked'].each do |term|
        expect(listed_ids(:producer_own, search: term)).to be_empty, term
      end
      expect(listed_ids(:producer_own, search: 'Matrix')).to match_array(world.ids(reach.fetch(:producer_own)))
      expect(listed_ids(:box_office, search: 'unrelated.patron')).to eq([stranger.id])
    end

    it 'shows a reachable patron their email' do
      world.patron_order_a.update_columns(email: 'ticket.a@example.com')

      expect(listed(:producer_own).to_json).to include('ticket.a@example.com')
    end

    it 'shows pass codes and pass holders to staff only' do
      pass_order = FactoryBot.create(:flex_pass_order, flex_pass_offer: world.offer_house,
                                                       address: world.patron_order_a)
      code = pass_order.flex_pass_line_item.flex_pass.code
      expect(world.patron_order_a.reload.is_current_flex_pass_holder?).to be(true)

      own = listed(:producer_own).to_json
      expect(own).to include('Matrix Ticketa')
      expect(own).not_to include(code, 'FlexPass')
      expect(listed(:box_office, search: 'Matrix Ticketa').to_json).to include(code, 'FlexPass Holder')
    end

    it 'offers New address to staff and Merge Selected to administrators' do
      expectations = { producer_own: [false, false], producer_default: [false, false],
                       box_office: [true, false], administrator: [true, true] }
      expectations.each do |persona, (new_link, merge)|
        as(persona)
        get '/admin/addresses'

        expect(response.body.include?('/admin/addresses/new')).to be(new_link), persona.to_s
        table_tag = response.body[/<table[^>]*\bid=['"]address-listing['"][^>]*>/]
        expect(table_tag.include?('data-can-merge')).to be(merge), persona.to_s
      end
    end
  end

  describe 'the order-entry patron lookup' do
    it "finds each theater user's own patrons and nobody else" do
      reach.each do |persona, patrons|
        expect(lookup(persona, 'Matrix').pluck('id')).to match_array(world.ids(patrons)), persona.to_s
      end
    end

    it 'finds nobody else by first and last name, last name alone or a full name' do
      ['Matrix Unrelated', 'Unrelated', 'Matrix Ticketb', 'Ticketb', 'Matrix Passholder'].each do |term|
        expect(lookup(:producer_own, term)).to be_empty, term
      end
      expect(lookup(:producer_own, 'Matrix Tagged').pluck('id')).to eq([world.patron_tag_a.id])
      expect(lookup(:box_office, 'Matrix Unrelated').pluck('id')).to eq([world.patron_unrelated.id])
    end

    it "lists the productions a patron attended at the user's own theaters only" do
      patron = world.patron_order_a
      patron.productions << [world.production_a, world.production_b]

      own = lookup(:producer_own, 'Matrix Ticketa').first.fetch('attended')
      expect(own).to include(world.production_a.name)
      expect(own).not_to include(world.production_b.name)
      staff = lookup(:box_office, 'Matrix Ticketa').first.fetch('attended')
      expect(staff).to include(world.production_a.name, world.production_b.name)
    end

    it 'still hands over the member code of a reachable patron' do
      membership_order = FactoryBot.create(:membership_order, address: world.patron_order_a)
      code = membership_order.membership_line_item.membership.member_code

      expect(lookup(:producer_own, 'Matrix Ticketa').first).to include('member_code' => code)
      expect(lookup(:producer_other, 'Matrix Ticketa')).to be_empty
    end
  end

  describe 'the tag label lookup' do
    before do
      AddressTag.create!(address: world.patron_order_b, theater: world.theater_b, tag_label: 'Matrix Backers',
                         tag_value: 'yes')
    end

    it "offers the labels in use at the user's own theaters" do
      as(:producer_own)
      get '/admin/addresses/autocomplete_tag', params: { term: 'Matrix' }
      expect(response.parsed_body).to eq(['Matrix List'])

      as(:producer_other)
      get '/admin/addresses/autocomplete_tag', params: { term: 'Matrix' }
      expect(response.parsed_body).to eq(['Matrix Backers'])

      as(:producer_copro)
      get '/admin/addresses/autocomplete_tag', params: { term: '' }
      expect(response.parsed_body).to be_empty
    end

    it 'offers every label to staff' do
      as(:box_office)
      get '/admin/addresses/autocomplete_tag', params: { term: 'Matrix' }

      expect(response.parsed_body).to include('Matrix List', 'Matrix Backers')
    end
  end

  describe 'the patron page' do
    it 'opens for the patrons a theater user reaches and for no others' do
      patrons = %i[patron_order_a patron_donor_a patron_tag_a patron_order_b patron_donor_b patron_order_default
                   patron_donor_default patron_lgl patron_unrelated patron_pass_holder]
      reach.each do |persona, reached|
        as(persona)
        patrons.each do |key|
          %W[/admin/addresses/#{world[key].id} /admin/addresses/#{world[key].id}/edit].each do |path|
            get '/login' # shows, and so clears, the notice left by a refusal
            outcome = matrix_request(:get, path)
            if reached.include?(key)
              expect(outcome).to be_authorized, "#{persona} #{path}"
            else
              expect(outcome).to be_admin_denied, "#{persona} #{path}"
            end
          end
        end
      end
    end

    it 'saves a change to a reachable patron and refuses one to any other' do
      change = { address: { phone: '555-0142' } }

      expect(ask(:producer_own, :patch, "/admin/addresses/#{world.patron_tag_a.id}", params: change)).to be_authorized
      expect(world.patron_tag_a.reload.phone).to eq('555-0142')
      expect(ask(:producer_own, :patch, "/admin/addresses/#{world.patron_order_b.id}", params: change))
        .to be_admin_denied
      expect(world.patron_order_b.reload.phone).not_to eq('555-0142')
    end

    it 'offers Edit, and shows no pass codes to a theater user' do
      patron = world.patron_order_a
      pass_order = FactoryBot.create(:flex_pass_order, flex_pass_offer: world.offer_house, address: patron)
      code = pass_order.flex_pass_line_item.flex_pass.code

      as(:producer_own)
      get "/admin/addresses/#{patron.id}"
      expect(response.body).to include("/admin/addresses/#{patron.id}/edit")
      expect(response.body).not_to include('Active Flex Passes', code)

      as(:box_office)
      get "/admin/addresses/#{patron.id}"
      expect(response.body).to include("/admin/addresses/#{patron.id}/edit", 'Active Flex Passes', code)
    end

    it "shows the order history when the patron has an order at the user's own theaters" do
      as(:producer_own)
      get "/admin/addresses/#{world.patron_order_a.id}"
      expect(response.body).to include('order-history-listing')

      # Reached through a tag; their only order is another theater's.
      FactoryBot.create(:donation_order, theater: world.theater_b, status: Order::PROCESSED,
                                         address: world.patron_tag_a)
      get "/admin/addresses/#{world.patron_tag_a.id}"
      expect(response.body).not_to include('order-history-listing')
      get "/admin/addresses/#{world.patron_tag_a.id}.json", params: { draw: '1', start: '0', length: '10' }
      expect(response.parsed_body.fetch('data')).to be_empty

      as(:box_office)
      get "/admin/addresses/#{world.patron_tag_a.id}"
      expect(response.body).to include('order-history-listing')
    end
  end

  describe 'creating a patron' do
    let(:fresh) { { address: { full_name: 'Entered Directly', email: 'entered.directly@example.com' } } }

    it 'is refused on the patron form for every theater user, with or without a form body' do
      AuthorizationMatrix::PRODUCERS.each do |persona|
        as(persona)
        expect do
          expect(matrix_request(:get, '/admin/addresses/new')).to be_admin_denied, persona.to_s
          expect(matrix_request(:post, '/admin/addresses', params: fresh)).to be_admin_denied, persona.to_s
          expect(matrix_request(:post, '/admin/addresses')).to be_admin_denied, persona.to_s
        end.not_to change(Address, :count)
      end
    end

    it 'works on the patron form for staff' do
      AuthorizationMatrix::STAFF.each do |persona|
        as(persona)
        expect(matrix_request(:get, '/admin/addresses/new')).to be_authorized
        expect { matrix_request(:post, '/admin/addresses', params: fresh.deep_dup) }
          .to change(Address, :count).by(1)
        Address.order(:id).last.destroy
      end
    end

    it 'happens for a theater user when they place an order, and the patron is then theirs' do
      ticket_class = world.ticket_class_a
      as(:producer_own)

      expect do
        outcome = matrix_request(:post, '/admin/ticket_orders', params: {
                                   submit_action: 'Place Order', uuid: SecureRandom.uuid,
                                   production_id: world.production_a.id,
                                   ticket_order: {
                                     performance_code: world.performance_a.performance_code,
                                     payment_type_id: world.ticket_order_a.payment_type.id,
                                     address_attributes: { full_name: 'Walkup Buyer', email: 'walkup@example.com' },
                                     ticket_line_items_attributes: {
                                       '0' => { ticket_class_id: ticket_class.id,
                                                ticket_class_code: ticket_class.class_code, ticket_count: 1 }
                                     }
                                   }
                                 })
        expect(outcome).to be_authorized
      end.to change(Address, :count).by(1)

      patron = Address.find_by!(email: 'walkup@example.com')
      expect(listed_ids(:producer_own)).to include(patron.id)
      expect(lookup(:producer_own, 'Walkup Buyer').pluck('id')).to eq([patron.id])
      expect(lookup(:producer_other, 'Walkup Buyer')).to be_empty
      expect(ask(:producer_own, :get, "/admin/addresses/#{patron.id}")).to be_authorized
    end
  end
end
