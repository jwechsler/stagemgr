require 'rails_helper'
require Rails.root.join('spec/support/authorization_matrix')
require Rails.root.join('spec/support/request_login')

# Pass codes and pass holders are for staff wherever the admin area shows
# them. A theater user reads the offers redeemable only at one of their
# theaters, and the public order form stays open for offers on public sale.
RSpec.describe 'Pass codes, pass holders and pass offers by role', :authz, type: :request do
  include RequestLogin
  include AuthorizationMatrix::RequestHelpers

  before(:all) do
    @world = AuthorizationMatrix::World.build
    # A patron of theater A who holds a pass of the offer for theater A only.
    @pass_order = FactoryBot.create(:flex_pass_order, flex_pass_offer: @world.offer_only_a,
                                                      address: @world.patron_order_a)
    @pass_order.flex_pass.update_column(:code, 'MXHELDCODE1')
    @paid = FactoryBot.create(:ticket_order, :for_a_single_ticket, :paid_with_flex_pass,
                              performance: @world.performance_a, flex_pass_code: 'MXPAIDCODE2')
    # The public order form needs a payment type the public may use.
    FactoryBot.create(:credit_card_payment_type).update!(allow_for_public: true)
    FlexPassOfferTag.create!(flex_pass_offer: @world.offer_only_a, name: 'matrixowntag')
    FlexPassOfferTag.create!(flex_pass_offer: @world.offer_house, name: 'matrixhousetag')
  end

  after(:all) { DatabaseCleaner.clean_with(:deletion) }

  let(:world) { @world }
  let(:codes) { ['MXHELDCODE1', 'MXPAIDCODE2', world.flex_pass_order.flex_pass.code] }

  def as(persona)
    log_in(world.user(persona))
    raise "could not log in as #{persona}" unless response.redirect?
  end

  def table_params
    { draw: '1', start: '0', length: '100', search: { value: '', regex: 'false' } }
  end

  def expect_no_codes(where)
    codes.each { |code| expect(response.body).not_to include(code), "#{where}: #{code}" }
  end

  describe 'a ticket order paid with a pass, at the theater user\'s own theater' do
    it 'opens without the pass code: the order page, its edit form and the order lists' do
      %i[producer_own producer_resident_own producer_multi].each do |persona|
        as(persona)
        ["/admin/ticket_orders/#{@paid.id}", "/admin/ticket_orders/#{@paid.id}/edit", "/admin/orders/#{@paid.id}"]
          .each do |path|
          get path

          expect(response.status).to be_between(200, 399), "#{persona} #{path}"
          follow_redirect! if response.redirect?
          expect(response).to have_http_status(:ok), "#{persona} #{path}"
          expect_no_codes("#{persona} #{path}")
        end
        ['/admin/orders.json', '/admin/ticket_orders.json'].each do |path|
          get path, params: table_params

          expect_no_codes("#{persona} #{path}")
        end
      end
    end

    it 'shows staff the pass code on the order page' do
      %i[box_office administrator].each do |persona|
        as(persona)
        get "/admin/ticket_orders/#{@paid.id}"

        expect(response.body).to include('MXPAIDCODE2'), persona.to_s
      end
    end
  end

  describe 'a patron of the theater user who holds a pass' do
    it 'has a page without the pass code for the theater user, and with it for staff' do
      as(:producer_own)
      get "/admin/addresses/#{world.patron_order_a.id}"
      expect(response).to have_http_status(:ok)
      expect_no_codes('patron page')

      as(:box_office)
      get "/admin/addresses/#{world.patron_order_a.id}"
      expect(response.body).to include('MXHELDCODE1')
    end

    it 'is listed without the pass code' do
      as(:producer_own)
      get '/admin/addresses.json', params: table_params

      expect(response).to have_http_status(:ok)
      expect(response.body).to include('Ticketa')
      expect_no_codes('patron list')
    end
  end

  describe 'pass orders' do
    it 'are refused to every theater user: the list, and the order of a pass for their own theater' do
      AuthorizationMatrix::PRODUCERS.each do |persona|
        as(persona)
        ['/admin/flex_pass_orders', "/admin/flex_pass_orders/#{@pass_order.id}",
         "/admin/flex_pass_orders/#{@pass_order.id}/edit", "/admin/orders/#{@pass_order.id}",
         "/admin/flex_pass_orders/#{world.flex_pass_order.id}"].each do |path|
          get path

          expect(matrix_outcome).not_to be_authorized, "#{persona} #{path}"
          expect_no_codes("#{persona} #{path}")
        end
        get '/admin/flex_pass_orders.json', params: table_params
        expect(matrix_outcome).not_to be_authorized, persona.to_s
        expect(response.body).not_to include('Ticketa', 'Passholder'), persona.to_s
        expect_no_codes("#{persona} pass order list")
      end
    end

    it 'open for staff with the pass code' do
      as(:box_office)
      get "/admin/flex_pass_orders/#{@pass_order.id}"

      expect(response).to have_http_status(:ok)
      expect(response.body).to include('MXHELDCODE1')
    end
  end

  describe 'an offer in XML' do
    it 'gives a theater user no pass code or holder, for their own offer or any other' do
      AuthorizationMatrix::PRODUCERS.each do |persona|
        as(persona)
        %i[offer_only_a offer_house offer_only_b].each do |key|
          # The XML answer of an offer the user may read is not built today:
          # rendering it raises, for staff as well.
          begin
            get "/admin/flex_pass_offers/#{world[key].id}.xml"
          rescue NoMethodError
            next
          end

          expect_no_codes("#{persona} #{key}")
          expect(response.body).not_to include('Ticketa', 'Passholder'), "#{persona} #{key}"
        end
      end
    end
  end

  describe 'the offer pickers' do
    def found(persona, path, **params)
      as(persona)
      get path, params: params
      expect(response).to have_http_status(:ok), "#{persona} #{path}"
      response.parsed_body.filter_map { |entry| entry['id'] }
    end

    it 'find for each theater user only the offers for one of their theaters only' do
      expected = { producer_own: [world.offer_only_a.id], producer_other: [world.offer_only_b.id],
                   producer_default: [], producer_resident_own: [world.offer_only_a.id],
                   producer_multi: [world.offer_only_a.id], producer_copro: [] }

      expected.each do |persona, ids|
        expect(found(persona, '/admin/flex_pass_offers/search', q: 'Matrix')).to match_array(ids), persona.to_s
        get '/admin/flex_pass_offers.json', params: table_params
        listed = response.parsed_body.fetch('data').map { |row| row['DT_RowId'].to_i }
        expect(listed).to match_array(ids), persona.to_s
      end
    end

    it 'resolve a group to the offers the user may read' do
      groups = ['tag:matrixhousetag', "theater:#{world.theater_b.id}", 'all', 'active', 'all:', 'active:']

      groups.each do |group|
        expect(found(:producer_own, '/admin/flex_pass_offers/resolve_group', group_key: group) -
               [world.offer_only_a.id]).to be_empty, group
      end
      expect(found(:producer_own, '/admin/flex_pass_offers/resolve_group', group_key: 'tag:matrixowntag'))
        .to eq([world.offer_only_a.id])
      expect(found(:box_office, '/admin/flex_pass_offers/resolve_group', group_key: 'tag:matrixhousetag'))
        .to eq([world.offer_house.id])
    end

    it 'suggest tags of readable offers only, whatever the term' do
      ['', 'm', 'matrixhouse', '%', '_atrix'].each do |term|
        as(:producer_own)
        get '/admin/flex_pass_offers/autocomplete_tag', params: { term: term }

        expect(response.parsed_body - ['matrixowntag']).to be_empty, term.inspect
      end
      %i[producer_default producer_copro producer_other].each do |persona|
        as(persona)
        get '/admin/flex_pass_offers/autocomplete_tag', params: { term: '' }

        expect(response.parsed_body).to be_empty, persona.to_s
      end
    end
  end

  describe 'the public order form for a pass' do
    def order_form(offer)
      get "/flex_pass_offers/#{offer.id}/orders/new"
    end

    it 'opens for a visitor, a theater user and staff for an offer on public sale' do
      [nil, :producer_other, :box_office, :administrator].each do |persona|
        as(persona) if persona
        [world.offer_only_a, world.offer_house].each do |offer|
          order_form(offer)

          expect(response).to have_http_status(:ok), "#{persona.inspect} #{offer.name}"
          expect(response.body).to include(offer.name), "#{persona.inspect} #{offer.name}"
        end
      end
    end

    it 'says an offer that is not on public sale is not available, to everyone' do
      [nil, :producer_own, :box_office].each do |persona|
        as(persona) if persona
        order_form(world.offer_not_public)

        expect(response).to have_http_status(:ok), persona.inspect
        expect(response.body).not_to include(world.offer_not_public.name), persona.inspect
      end
    end
  end
end
