require 'rails_helper'
require Rails.root.join('spec/support/authorization_matrix')

# A theater user works with the orders, productions and performances of their
# own theaters. The request matrix asks about each admin address once; these
# examples cover what one request per address does not: what a list holds,
# what a posted performance code may point at, and every theater-user persona
# where the matrix signs in two.
RSpec.describe 'Theater user orders and productions', :authz, type: :request do
  include RequestLogin
  include AuthorizationMatrix::RequestHelpers

  before(:all) { @world = AuthorizationMatrix::World.build }
  after(:all) { DatabaseCleaner.clean_with(:deletion) }

  let(:world) { @world }

  before { allow(Resque).to receive(:enqueue) }

  def as(persona)
    log_in(world.user(persona))
    raise "could not log in as #{persona}" unless response.redirect?
  end

  def ask(persona, verb, path, **)
    as(persona)
    matrix_request(verb, path, **)
  end

  describe 'order lists' do
    let(:pass_order_of_a) do
      FactoryBot.create(:flex_pass_order, flex_pass_offer: world.offer_house, address: world.patron_pass_holder)
                .tap { |order| order.update_columns(theater_id: world.theater_a.id) }
    end

    it "hold a theater user's own ticket and donation orders and no other theater's" do
      listed = Order.allowed_for(world.user(:producer_own)).pluck(:id)

      expect(listed).to match_array(world.ids(%i[ticket_order_a donation_order_a]))
    end

    it 'leave out a pass order that carries the theater, as the order page does' do
      pass_order_of_a

      expect(Order.allowed_for(world.user(:producer_own)).pluck(:id)).not_to include(pass_order_of_a.id)
      expect(world.ability(:producer_own).can?(:read, pass_order_of_a)).to be(false)
    end

    it 'hold every order for staff' do
      pass_order_of_a

      AuthorizationMatrix::STAFF.each do |persona|
        expect(Order.allowed_for(world.user(persona)).count).to eq(Order.count)
      end
    end

    it "answer the orders table with the user's own orders only" do
      as(:producer_own)
      get '/admin/orders.json'

      ids = response.parsed_body.fetch('data').map { |row| row['DT_RowId'].to_s[/\d+/].to_i }
      expect(ids).to match_array(world.ids(%i[ticket_order_a donation_order_a]))
    end
  end

  describe 'the performance an order is placed on' do
    let(:own_order) { world.ticket_order_a }
    let(:foreign_code) { world.performance_b.performance_code }

    it 'cannot be changed to a performance of another theater' do
      outcome = ask(:producer_own, :patch, "/admin/ticket_orders/#{own_order.id}",
                    params: { submit_action: 'Update Note', ticket_order: { performance_code: foreign_code } })

      expect(outcome).to be_admin_denied
      expect(own_order.reload.performance_id).to eq(world.performance_a.id)
      expect(own_order.theater_id).to eq(world.theater_a.id)
    end

    it 'cannot be a performance of another theater on a new order' do
      params = { production_id: world.production_b.id, ticket_order: { performance_code: foreign_code } }

      expect { expect(ask(:producer_own, :post, '/admin/ticket_orders', params: params)).to be_admin_denied }
        .not_to change(Order, :count)
    end

    it "may be one of the user's own performances" do
      params = { production_id: world.production_a.id,
                 ticket_order: { performance_code: world.performance_a.performance_code } }

      expect(ask(:producer_own, :post, '/admin/ticket_orders', params: params)).not_to be_admin_denied
    end

    it 'is not checked against a theater for staff' do
      AuthorizationMatrix::STAFF.each do |persona|
        outcome = ask(persona, :patch, "/admin/ticket_orders/#{own_order.id}",
                      params: { submit_action: 'Update Note',
                                ticket_order: { performance_code: world.performance_a.performance_code } })

        expect(outcome).to be_authorized
        reset!
      end
    end
  end

  describe 'special offer lookup on the order form' do
    def lookup(persona, performance)
      as(persona)
      get '/admin/ticket_orders/autocomplete_special_offer_special_offer_code',
          params: { performance_id: performance.id, term: '' }
      response.parsed_body
    end

    before do
      FactoryBot.create(:percent_off_special_offer, production_id: world.production_b.id, code: 'MXOFFER')
    end

    it "answers nothing for another theater's performance" do
      expect(lookup(:producer_own, world.performance_b)).to eq([])
    end

    it 'answers staff as before' do
      expect(lookup(:box_office, world.performance_b).pluck('value')).to include('MXOFFER')
    end
  end

  describe 'exchange' do
    AuthorizationMatrix::PRODUCERS.each do |persona|
      it "is refused to #{persona}, for their own theater's order too" do
        order = { producer_other: world.ticket_order_b, producer_default: world.ticket_order_default }
                .fetch(persona, world.ticket_order_a)
        base = "/admin/ticket_orders/#{order.id}/exchange_ticket_orders"

        expect(ask(persona, :get, "#{base}/new")).to be_admin_denied
        reset!
        expect(ask(persona, :post, base, params: { ticket_order: { performance_code: '' } })).to be_admin_denied
        expect(order.reload.status).to eq(Order::PROCESSED)
      end
    end
  end

  describe "a theater's productions and performances" do
    let(:theater_b_base) { "/admin/theaters/#{world.theater_b.id}/productions" }

    it "list the user's own theater's productions" do
      as(:producer_own)
      get "/admin/theaters/#{world.theater_a.id}/productions.json"

      expect(response.body).to include(world.production_a.name)
      expect(response.body).not_to include(world.production_b.name)
    end

    it "refuse another theater's list, page and data alike" do
      ['', '.json', '.xml'].each do |format|
        expect(ask(:producer_own, :get, "#{theater_b_base}#{format}")).to be_admin_denied
        reset!
      end
    end

    it "refuse another theater's performances" do
      ['.json', "/#{world.performance_b.id}", "/#{world.performance_b.id}.xml"].each do |rest|
        path = "#{theater_b_base}/#{world.production_b.id}/performances#{rest}"

        expect(ask(:producer_own, :get, path)).to be_admin_denied
        reset!
      end
    end

    it "refuse another theater's production named under the user's own theater" do
      base = "/admin/theaters/#{world.theater_a.id}/productions/#{world.production_b.id}"

      [base, "#{base}/performances.json", "#{base}/performances/#{world.performance_b.id}"].each do |path|
        expect(ask(:producer_own, :get, path)).to be_admin_denied
        reset!
      end
    end
  end

  describe 'a festival page' do
    let(:festival) { FactoryBot.create(:festival) }

    before do
      [world.production_a, world.production_b].each { |production| production.update_columns(festival_id: festival.id) }
    end

    it "shows a theater user their own member productions, and no link to edit the festival" do
      as(:producer_own)
      get "/admin/festivals/#{festival.id}"

      expect(response).to have_http_status(:ok)
      expect(response.body).to include(world.production_a.name)
      expect(response.body).not_to include(world.production_b.name, world.theater_b.name)
      expect(response.body).not_to include(edit_admin_festival_path(festival))
    end

    it 'says so when none of the member productions is theirs' do
      as(:producer_multi)
      world.production_a.update_columns(festival_id: nil)
      get "/admin/festivals/#{festival.id}"

      expect(response.body).to include('No productions are assigned to this festival yet.')
      expect(response.body).not_to include(world.production_b.name)
    end

    it 'counts only their own member productions in the list of festivals' do
      as(:producer_own)
      get '/admin/festivals'

      expect(response.body).to include('<td>1</td>')
      expect(response.body).not_to include(edit_admin_festival_path(festival))
    end

    it 'shows staff every member production and the edit link' do
      as(:box_office)
      get "/admin/festivals/#{festival.id}"

      expect(response.body).to include(world.production_a.name, world.production_b.name,
                                       edit_admin_festival_path(festival))
    end
  end

  describe 'an id no record has' do
    let(:path) { "/admin/orders/#{AuthorizationMatrix::MISSING_ID}" }

    it 'is refused to a theater user like a record of another theater, with no error report' do
      missing = ask(:producer_own, :get, path)
      reset!
      foreign = ask(:producer_own, :get, "/admin/orders/#{world.ticket_order_b.id}")

      expect(missing).to be_admin_denied
      expect(missing.signature).to eq(foreign.signature)
    end

    it 'is still reported as a missing record for staff' do
      AuthorizationMatrix::STAFF.each do |persona|
        outcome = ask(persona, :get, path)

        expect(outcome).to be_admin_not_found
        expect(outcome.error).to include("Couldn't find Order")
        reset!
      end
    end
  end
end
