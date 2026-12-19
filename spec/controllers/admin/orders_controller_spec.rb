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
  # it, and a single Fulfill refuses it (Issue Paper Ticket comes first).
  describe 'fulfilling digital ticket orders' do
    before { allow(PrintingService).to receive(:print_orders).and_return(['BATCH-D']) }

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
      it 'refuses a digital order, leaving it digital and Processed with nothing queued to print' do
        order = processed_order(digital: true)

        get :fulfill, params: { id: order.id }

        expect(flash[:error]).to eq(
          'A digital ticket order is fulfilled by scanning its code at the door. ' \
          'Use Issue Paper Ticket first to print it.'
        )
        order.reload
        expect(order).to be_digital_ticket
        expect(order.status).to eq(Order::PROCESSED)
        expect(PrintingService).not_to have_received(:print_orders)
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

  # For staff handing out tickets from the Print Tickets list while a printer
  # is unavailable: the order is fulfilled and nothing is sent to print.
  describe 'POST #fulfill_without_printing' do
    before { allow(PrintingService).to receive(:print_orders) }

    let(:order) { FactoryBot.create(:ticket_order, :for_a_pair_of_tickets, :paid_with_cash) }

    def expect_nothing_printed
      expect(PrintingService).not_to have_received(:print_orders)
      expect(Resque).not_to have_received(:enqueue).with(PrintBatchJob, any_args)
    end

    it 'fulfills a processed paper order without printing' do
      post :fulfill_without_printing, params: { id: order.id }

      expect(response).to redirect_to(admin_order_path(order))
      expect(flash[:notice]).to eq('Order marked fulfilled. No tickets were printed.')
      order.reload
      expect(order.status).to eq(Order::FULFILLED)
      expect(order.fulfilled_via).to be_nil
      expect(order.fulfilled_at).to be_present
      expect_nothing_printed
    end

    it 'refuses a digital order, leaving it Processed' do
      venue = order.performance.production.venue
      FactoryBot.create(:visit_block, :digital_ticket, location: venue.location, venues: [venue])
      order.update!(digital_ticket: true)

      post :fulfill_without_printing, params: { id: order.id }

      expect(response).to redirect_to(admin_order_path(order))
      expect(flash[:error]).to eq(Admin::OrdersController::DIGITAL_FULFILLED_BY_SCAN)
      expect(order.reload.status).to eq(Order::PROCESSED)
      expect_nothing_printed
    end

    it 'refuses an order that is already fulfilled, leaving its stamp alone' do
      order.status = Order::FULFILLED
      order.stamp_fulfillment(DigitalTicketable::FULFILLED_VIA_PAPER)
      order.save!

      post :fulfill_without_printing, params: { id: order.id }

      expect(response).to redirect_to(admin_order_path(order))
      expect(flash[:error]).to eq(
        'Only a processed or unclaimed order can be fulfilled. This order is fulfilled.'
      )
      expect(order.reload.fulfilled_via).to eq('paper')
      expect_nothing_printed
    end

    it 'refuses a non-ticket order' do
      donation = FactoryBot.create(:donation_order)
      status_before = donation.status

      post :fulfill_without_printing, params: { id: donation.id }

      expect(response).to redirect_to(admin_order_path(donation))
      expect(flash[:error]).to eq('Only a ticket order can be fulfilled without printing.')
      expect(donation.reload.status).to eq(status_before)
    end

    it 'refuses a theater user, who may not fulfill' do
      theater_user = FactoryBot.create(:user, theaters: [FactoryBot.create(:theater)])
      allow(controller).to receive(:current_user).and_return(theater_user)

      post :fulfill_without_printing, params: { id: order.id }

      expect(response).to redirect_to(root_path)
      expect(order.reload.status).to eq(Order::PROCESSED)
      expect_nothing_printed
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
