require 'rails_helper'

RSpec.describe Admin::OrdersController, type: :controller do
  let(:admin_user) { FactoryBot.create(:admin_user) }

  before do
    allow(controller).to receive(:current_user).and_return(admin_user)
    allow(Resque).to receive(:enqueue)
  end

  describe '#lgl_replicate' do
    let(:donation) { FactoryBot.create(:donation_order) }

    context 'when LGL is enabled' do
      before { allow(Lgl).to receive(:enabled?).and_return(true) }

      it 'queues the gift and returns to the donation page' do
        post :lgl_replicate, params: { id: donation.id }

        expect(Resque).to have_received(:enqueue).with(LglReplicateDonationJob, donation.id)
        expect(response).to redirect_to(admin_donation_order_path(donation))
        expect(flash[:notice]).to eq("Queued the LGL gift for order ##{donation.id}")
      end

      it 'refuses a ticket order without queuing' do
        ticket_order = FactoryBot.create(:ticket_order)

        post :lgl_replicate, params: { id: ticket_order.id }

        expect(Resque).not_to have_received(:enqueue).with(LglReplicateDonationJob, anything)
        expect(response).to redirect_to(admin_order_path(ticket_order))
        expect(flash[:alert]).to eq('Only donations are sent to LGL as gifts')
      end

      it 'refuses a box office user without queuing' do
        allow(controller).to receive(:current_user).and_return(FactoryBot.create(:user, is_box_office_user: true))

        post :lgl_replicate, params: { id: donation.id }

        expect(Resque).not_to have_received(:enqueue).with(LglReplicateDonationJob, anything)
        expect(response).to redirect_to(root_path)
      end

      it 'refuses a theater user without queuing' do
        theater_user = FactoryBot.create(:user, theaters: [FactoryBot.create(:theater)])
        allow(controller).to receive(:current_user).and_return(theater_user)

        post :lgl_replicate, params: { id: donation.id }

        expect(Resque).not_to have_received(:enqueue).with(LglReplicateDonationJob, anything)
        expect(response).to redirect_to(root_path)
      end
    end

    context 'when LGL is disabled' do
      it 'redirects with the not-configured alert and queues nothing' do
        post :lgl_replicate, params: { id: donation.id }

        expect(Resque).not_to have_received(:enqueue).with(LglReplicateDonationJob, anything)
        expect(response).to redirect_to(admin_donation_order_path(donation))
        expect(flash[:alert]).to eq(Admin::LglSyncController::NOT_CONFIGURED)
      end
    end
  end

  # A digital ticket order is fulfilled by a door scan: bulk printing skips
  # it, and a single Fulfill switches it to pickup before printing.
  describe 'fulfilling digital ticket orders' do
    before { allow(PrintingService).to receive(:print_orders).and_return('BATCH-D') }

    def processed_order(digital: false)
      order = FactoryBot.create(:ticket_order, :for_a_pair_of_tickets, :paid_with_cash)
      venue = order.performance.production.venue
      FactoryBot.create(:visit_block, :digital_ticket, location: venue.location, venues: [venue])
      order.update!(digital_ticket: true) if digital
      order.reload
    end

    describe 'POST #fulfill_selected' do
      it 'prints a pickup order, skips a digital order and refuses a held one' do
        pickup = processed_order
        digital = processed_order(digital: true)
        held = FactoryBot.create(:ticket_order, :for_a_pair_of_tickets)
        held.update_column(:status, Order::HOLD)

        post :fulfill_selected, params: { ids: [pickup.id, digital.id, held.id] }

        expect(response.parsed_body).to eq(
          pickup.id.to_s => { 'success' => true },
          digital.id.to_s => { 'success' => false, 'skipped' => 'digital' },
          held.id.to_s => { 'success' => false }
        )
        expect(digital.reload.status).to eq(Order::PROCESSED)
        expect(digital).to be_digital_ticket
        expect(PrintingService).to have_received(:print_orders).with([pickup.id], anything).once
        expect(PrintingService).not_to have_received(:print_orders).with([digital.id], anything)
      end
    end

    describe 'GET #fulfill' do
      it 'switches a digital order to pickup, keeps its token and queues the print' do
        order = processed_order(digital: true)
        token = order.ticket_token
        expect(token).to be_present

        get :fulfill, params: { id: order.id }

        order.reload
        expect(order).not_to be_digital_ticket
        expect(order.ticket_token).to eq(token)
        expect(PrintingService).to have_received(:print_orders).with([order.id], batch_type: :individual)
        expect(flash[:notice]).to start_with('Switched to box office pickup. Print request submitted.')
      end

      it 'prints a pickup order without mentioning a switch' do
        order = processed_order

        get :fulfill, params: { id: order.id }

        expect(PrintingService).to have_received(:print_orders).with([order.id], batch_type: :individual)
        expect(flash[:notice]).to start_with('Print request submitted.')
        expect(flash[:notice]).not_to include('Switched')
      end
    end
  end

  describe 'GET #index' do
    render_views

    it 'has the hidden notice for digital orders skipped by Fulfill selected' do
      get :index

      notice = Nokogiri::HTML(response.body).at_css('#fulfill-selected-notice')
      expect(notice).to be_present
      expect(notice['class'].split).to include('callout', 'warning', 'hide')
    end
  end
end
