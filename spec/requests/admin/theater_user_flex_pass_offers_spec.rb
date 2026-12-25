require 'rails_helper'
require Rails.root.join('spec/support/authorization_matrix')
require Rails.root.join('spec/support/request_login')

# A theater user sees the pass offers that can be redeemed only at one of
# their theaters. Pass codes and pass holders are for staff.
RSpec.describe 'Flex pass offers for a theater user', :authz, type: :request do
  include RequestLogin
  include AuthorizationMatrix::RequestHelpers

  before(:all) do
    @world = AuthorizationMatrix::World.build
    @holder = FactoryBot.create(:address, first_name: 'Matrix', last_name: 'Holdera', full_name: 'Matrix Holdera')
    @pass_order = FactoryBot.create(:flex_pass_order, flex_pass_offer: @world.offer_only_a, address: @holder)
    @pass = @pass_order.flex_pass
    @pass.update_column(:code, 'MXPASSCODE1')
    FlexPassOfferTag.create!(flex_pass_offer: @world.offer_only_a, name: 'matrixowntag')
    FlexPassOfferTag.create!(flex_pass_offer: @world.offer_house, name: 'matrixhousetag')
  end

  after(:all) { DatabaseCleaner.clean_with(:deletion) }

  let(:world) { @world }
  let(:offer) { world.offer_only_a }

  def as(persona)
    log_in(world.user(persona))
    raise "could not log in as #{persona}" unless response.redirect?
  end

  def table_params
    { draw: '1', start: '0', length: '100', search: { value: '', regex: 'false' } }
  end

  describe 'the offer page' do
    %i[producer_own producer_resident_own producer_multi].each do |persona|
      it "opens for #{persona} without the passes table, pass codes or pass holders" do
        as(persona)
        get "/admin/flex_pass_offers/#{offer.id}"

        expect(response).to have_http_status(:ok)
        expect(response.body).to include(offer.name)
        expect(response.body).not_to include('flex-pass-offer-passes-listing', 'Outstanding passes', @pass.code,
                                             'Holdera')
      end
    end

    it 'has the passes table for staff' do
      %i[box_office administrator].each do |persona|
        as(persona)
        get "/admin/flex_pass_offers/#{offer.id}"

        expect(response.body).to include('flex-pass-offer-passes-listing'), persona.to_s
      end
    end

    it 'is refused to a theater user for any other offer, on public sale or not' do
      { producer_own: %i[offer_only_b offer_house offer_all_but_a offer_not_public],
        producer_other: %i[offer_only_a offer_house offer_all_but_a],
        producer_default: %i[offer_only_a offer_house], producer_copro: %i[offer_only_a offer_house] }
        .each do |persona, offers|
        as(persona)
        offers.each do |key|
          get "/admin/flex_pass_offers/#{world[key].id}"

          expect(matrix_outcome).to be_admin_denied, "#{persona} #{key}"
        end
      end
    end
  end

  describe 'the passes of an offer' do
    it 'are refused to every theater user, in every format that lists them' do
      AuthorizationMatrix::PRODUCERS.each do |persona|
        as(persona)
        [offer, world.offer_house, world.offer_only_b].each do |record|
          get "/admin/flex_pass_offers/#{record.id}.json", params: table_params

          expect(matrix_outcome).to be_admin_denied, "#{persona} #{record.name}"
          expect(response.body).not_to include(@pass.code, 'Holdera'), persona.to_s
        end
      end
    end

    it 'are listed for staff' do
      %i[box_office administrator].each do |persona|
        as(persona)
        get "/admin/flex_pass_offers/#{offer.id}.json", params: table_params

        expect(response).to have_http_status(:ok), persona.to_s
        expect(response.body).to include(@pass.code, 'Holdera'), persona.to_s
      end
    end
  end

  describe 'the offer list and pickers' do
    it 'list only offers for one of their theaters only' do
      as(:producer_own)
      get '/admin/flex_pass_offers.json', params: table_params
      listed = response.parsed_body.fetch('data').map { |row| row['DT_RowId'].to_i }
      get '/admin/flex_pass_offers/search', params: { q: 'Matrix' }
      found = response.parsed_body.filter_map { |entry| entry['id'] }

      expect(listed).to eq([offer.id])
      expect(found).to eq([offer.id])
      expect(response.body).not_to include(@pass.code, 'Holdera')
    end

    it 'list nothing for a theater user with no such offer' do
      %i[producer_default producer_copro].each do |persona|
        as(persona)
        get '/admin/flex_pass_offers.json', params: table_params

        expect(response.parsed_body.fetch('data')).to be_empty, persona.to_s
      end
    end

    it 'suggest only the tags of offers the user may read' do
      as(:producer_own)
      get '/admin/flex_pass_offers/autocomplete_tag', params: { term: 'matrix' }
      own = response.parsed_body
      as(:producer_other)
      get '/admin/flex_pass_offers/autocomplete_tag', params: { term: 'matrix' }
      other = response.parsed_body
      as(:box_office)
      get '/admin/flex_pass_offers/autocomplete_tag', params: { term: 'matrix' }

      expect(own).to eq(['matrixowntag'])
      expect(other).to be_empty
      expect(response.parsed_body).to contain_exactly('matrixowntag', 'matrixhousetag')
    end
  end

  describe 'a ticket order paid with a pass' do
    before(:all) do
      @paid = FactoryBot.create(:ticket_order, :for_a_single_ticket, :paid_with_flex_pass,
                                performance: @world.performance_a, flex_pass_code: 'MXPASSCODE2')
    end

    it 'shows the pass code on the order page, in its payments and its history, to staff only' do
      as(:producer_own)
      get "/admin/ticket_orders/#{@paid.id}"
      expect(response).to have_http_status(:ok)
      expect(response.body).not_to include('MXPASSCODE2')

      as(:box_office)
      get "/admin/ticket_orders/#{@paid.id}"
      expect(response.body.scan('MXPASSCODE2').size).to be >= 2
    end
  end
end
