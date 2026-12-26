require 'rails_helper'
require Rails.root.join('spec/support/authorization_matrix')

# The Cancel Order and Fulfill Order links on the admin order pages are shown
# to the users whose request the controller would carry out for that order.
RSpec.describe 'Cancel Order and Fulfill Order on the admin order pages', :authz, type: :request do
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

  # The order's page as the persona's browser ends up showing it: a held order
  # is sent on from its show address to its edit form.
  def order_page(path)
    get path
    3.times { follow_redirect! if response.redirect? }
    expect(response).to have_http_status(:ok)
    expect(flash[:alert]).to be_nil
    Nokogiri::HTML(response.body)
  end

  def links(page, text)
    page.css('a').select { |node| node.text.squish == text }.pluck('href')
  end

  describe 'a held ticket order' do
    let!(:held) do
      world.ticket_order_a.payment_type.update_columns(allow_theater_user_holds: true)
      FactoryBot.create(:ticket_order, :for_a_single_ticket, performance: world.performance_a, status: Order::HOLD,
                                                             address: world.patron_order_a)
    end
    let(:page) { order_page("/admin/orders/#{held.id}") }

    context 'when its production is not in season seating' do
      it 'has no Cancel Order link for a theater user of its theater' do
        as(:producer_own)

        page
        expect(request.path).to eq("/admin/ticket_orders/#{held.id}/edit")
        expect(links(page, 'Cancel Order')).to be_empty
      end

      AuthorizationMatrix::STAFF.each do |persona|
        it "has the Cancel Order link for #{persona}" do
          as(persona)

          expect(links(page, 'Cancel Order')).to eq(["/admin/orders/#{held.id}/cancel"])
        end
      end
    end

    context 'when its production is in season seating' do
      before { world.production_a.update_columns(status: Production::SEASONSEATING) }
      after { world.production_a.update_columns(status: Production::ACTIVE) }

      it 'has the season seating Cancel Order link for a theater user of its theater, and it cancels the order' do
        as(:producer_own)

        expect(links(page, 'Cancel Order')).to eq(["/admin/ticket_orders/#{held.id}/cancel_held_during_seating"])
        expect(matrix_request(:post, "/admin/ticket_orders/#{held.id}/cancel_held_during_seating")).to be_authorized
        expect(Order.exists?(held.id)).to be(false)
      end

      AuthorizationMatrix::STAFF.each do |persona|
        it "has the same Cancel Order link as in any other status for #{persona}" do
          as(persona)

          expect(links(page, 'Cancel Order')).to eq(["/admin/orders/#{held.id}/cancel"])
        end
      end
    end
  end

  describe 'a settled ticket order' do
    it 'has no Cancel Order link for anyone who may read it' do
      [:producer_own, *AuthorizationMatrix::STAFF].each do |persona|
        reset!
        as(persona)

        expect(links(order_page("/admin/ticket_orders/#{world.ticket_order_a.id}"), 'Cancel Order')).to be_empty
      end
    end
  end

  # A held donation order's links are covered in
  # spec/views/admin/donation_orders/show.html.haml_spec.rb.
  describe 'a processed donation order' do
    let(:processed) { world.donation_order_a }

    AuthorizationMatrix::STAFF.each do |persona|
      it "has Fulfill Order for #{persona}" do
        as(persona)

        page = order_page("/admin/donation_orders/#{processed.id}")
        expect(links(page, 'Fulfill Order')).to eq(["/admin/orders/#{processed.id}/fulfill"])
        expect(links(page, 'Cancel Order')).to be_empty
      end
    end

    it 'has neither link for a theater user of its theater' do
      as(:producer_own)

      page = order_page("/admin/donation_orders/#{processed.id}")
      expect(links(page, 'Fulfill Order')).to be_empty
      expect(links(page, 'Cancel Order')).to be_empty
    end
  end

  describe 'a flex pass order' do
    let(:pass_order) { world.flex_pass_order }

    AuthorizationMatrix::STAFF.each do |persona|
      it "has Cancel Order and, while it can be fulfilled, Fulfill Order for #{persona}" do
        as(persona)
        pass_order.update_columns(status: Order::PROCESSED)

        page = order_page("/admin/flex_pass_orders/#{pass_order.id}")
        expect(links(page, 'Cancel Order')).to eq(["/admin/orders/#{pass_order.id}/cancel"])
        expect(links(page, 'Fulfill Order')).to eq(["/admin/orders/#{pass_order.id}/fulfill"])

        pass_order.update_columns(status: Order::FULFILLED)
        page = order_page("/admin/flex_pass_orders/#{pass_order.id}")
        expect(links(page, 'Cancel Order')).to eq(["/admin/orders/#{pass_order.id}/cancel"])
        expect(links(page, 'Fulfill Order')).to be_empty
      end
    end
  end
end
