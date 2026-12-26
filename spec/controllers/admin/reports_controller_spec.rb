require 'rails_helper'

RSpec.describe Admin::ReportsController, type: :controller do
  let(:admin_user) { FactoryBot.create(:admin_user) }

  before do
    allow(controller).to receive(:current_user).and_return(admin_user)
  end

  # These errors are raised by parse_date_params BEFORE process_report runs,
  # so they must be caught by the controller-level rescue_from, not the
  # rescue block inside process_report.
  describe 'report parameter errors raised outside process_report' do
    it 'flashes an error for a date range beyond the configured maximum' do
      get :membership_usage, params: { starting_date: '2020-01-01', ending_date: '2025-12-31' }

      expect(response).to redirect_to(admin_reports_path)
      expect(flash[:error]).to include('Date range too large')
    end

    it 'flashes an error for an unparseable date' do
      get :membership_usage, params: { starting_date: 'not-a-date', ending_date: '2025-12-31' }

      expect(response).to redirect_to(admin_reports_path)
      expect(flash[:error]).to include('Invalid starting date format')
    end

    it 'covers the flex pass patron report the same way' do
      get :flex_pass_patron_report, params: { starting_date: '2020-01-01', ending_date: '2025-12-31' }

      expect(response).to redirect_to(admin_reports_path)
      expect(flash[:error]).to include('Date range too large')
    end
  end

  describe '#order_dump' do
    let!(:production) { FactoryBot.create(:production) }

    it 'enqueues the attendee export with the permitted production ids' do
      expect(Resque).to receive(:enqueue)
        .with(ProductionAttendeeExport, [production.id], anything, admin_user.id)

      post :order_dump, params: { report: { production_ids: [production.id.to_s] } }

      expect(response).to redirect_to(admin_reports_path)
      expect(flash[:notice]).to be_present
    end

    it 'flashes a parameter error when nothing is selected' do
      expect(Resque).not_to receive(:enqueue)

      post :order_dump, params: { report: { production_ids: [] } }

      expect(response).to redirect_to(admin_reports_path)
      expect(flash[:error]).to include('Select at least one production')
    end

    it 'strips ids the current user is not authorized to report on' do
      theater       = FactoryBot.create(:theater)
      other_theater = FactoryBot.create(:theater)
      theater_user  = FactoryBot.create(:user, theaters: [theater])
      allow(controller).to receive(:current_user).and_return(theater_user)

      mine    = FactoryBot.create(:production, theater: theater)
      foreign = FactoryBot.create(:production, theater: other_theater)

      expect(Resque).to receive(:enqueue)
        .with(ProductionAttendeeExport, [mine.id], anything, theater_user.id)

      post :order_dump, params: { report: { production_ids: [mine.id.to_s, foreign.id.to_s] } }
    end
  end

  # Digital ticket orders are fulfilled by a door scan, never by the print run.
  describe 'POST #fulfill_tickets with a digital ticket order' do
    let!(:pickup) { FactoryBot.create(:ticket_order, :for_a_pair_of_tickets, :paid_with_cash) }
    let!(:digital) do
      venue = pickup.performance.production.venue
      FactoryBot.create(:visit_block, :digital_ticket, location: venue.location, venues: [venue])
      order = FactoryBot.create(:ticket_order, :for_a_pair_of_tickets, :paid_with_cash,
                                performance: pickup.performance)
      order.update!(digital_ticket: true)
      order
    end
    let(:through_day) { pickup.performance.performance_date }

    before do
      allow(PrintingService).to receive(:print_orders).and_return(['BATCH-P'])
      allow(Resque).to receive(:enqueue)
      expect(digital.reload).to be_digital_ticket
      expect([pickup.reload.status, digital.status]).to all(eq(Order::PROCESSED))
    end

    it 'sends only the pickup order to the printer' do
      Rails.configuration.x.tktprint = { 'service' => 'http://tktprint.test' }

      post :fulfill_tickets, params: { through_day: through_day.to_s }

      expect(PrintingService).to have_received(:print_orders).with([pickup.id], batch_type: :bulk).once
      expect(response).to redirect_to(admin_reports_path)
    end

    it 'lists both the pickup and the digital order when the printer has no service, printing neither' do
      Rails.configuration.x.tktprint = { 'service' => '' }

      post :fulfill_tickets, params: { through_day: through_day.to_s }

      expect(Resque).to have_received(:enqueue)
        .with(TicketReservationsExport, contain_exactly(pickup.id, digital.id), admin_user.id).once
      expect(PrintingService).not_to have_received(:print_orders)
    end

    it 'lists the digital order too when Download is pressed' do
      Rails.configuration.x.tktprint = { 'service' => 'http://tktprint.test' }

      post :fulfill_tickets, params: { through_day: through_day.to_s, download_csv: 'Download' }

      expect(Resque).to have_received(:enqueue)
        .with(TicketReservationsExport, contain_exactly(pickup.id, digital.id), admin_user.id).once
      expect(PrintingService).not_to have_received(:print_orders)
    end
  end

  # The print run covers one ticket printer at a time: the venues that route to it.
  describe 'POST #fulfill_tickets by ticket printer' do
    let!(:building) { FactoryBot.create(:location, home: true, name: 'Main Building') }
    let!(:main_stage) { FactoryBot.create(:venue, location: building, ticket_printer: 'main_box_office') }
    let!(:studio) { FactoryBot.create(:venue, location: building, ticket_printer: 'second_counter') }
    let!(:annex_room) { FactoryBot.create(:venue, ticket_printer: nil) }
    let!(:kiosk_room) { FactoryBot.create(:venue, ticket_printer: 'lobby_kiosk') }
    let!(:main_order) { processed_order_at(main_stage) }
    let!(:studio_order) { processed_order_at(studio) }
    let!(:annex_order) { processed_order_at(annex_room) }
    let!(:kiosk_order) { processed_order_at(kiosk_room) }
    let(:through_day) { main_order.performance.performance_date }
    let(:through) { through_day.strftime('%m/%d/%Y') }
    let(:queued_text) { "is queued for generation. You'll receive notification when the process is complete." }

    def processed_order_at(venue)
      production = FactoryBot.create(:production, venue: venue)
      performance = FactoryBot.create(:general_admission, production: production)
      FactoryBot.create(:ticket_order, :for_a_pair_of_tickets, :paid_with_cash, performance: performance)
    end

    def configure_printers(default_service:)
      Rails.configuration.x.tktprint = {
        'service' => default_service,
        'printers' => {
          'main_box_office' => { 'label' => 'Main Box Office' },
          'second_counter' => { 'label' => 'Second Counter', 'service' => 'https://counter:pw@second.test' }
        }
      }
    end

    before do
      configure_printers(default_service: 'http://tktprint.test:3000')
      allow(PrintingService).to receive(:print_orders).and_return(['BATCH-L'])
      allow(Resque).to receive(:enqueue)
      orders = [main_order, studio_order, annex_order, kiosk_order].map(&:reload)
      expect(orders.map(&:status)).to all(eq(Order::PROCESSED))
      expect(orders.map { |order| order.performance.performance_date }.uniq).to eq([through_day])
    end

    context 'when Print is pressed for a printer with a print service' do
      it "passes only the chosen named printer's venue orders to the printer" do
        post :fulfill_tickets, params: { through_day: through_day.to_s, printer: 'second_counter' }

        expect(PrintingService).to have_received(:print_orders).with([studio_order.id], batch_type: :bulk).once
        expect(response).to redirect_to(admin_reports_path)
      end

      it 'prints two venues in one location on different printers separately' do
        post :fulfill_tickets, params: { through_day: through_day.to_s, printer: 'main_box_office' }

        expect(PrintingService).to have_received(:print_orders).with([main_order.id], batch_type: :bulk).once
      end

      it 'uses the default printer, with its no-handle and undefined-handle venues, when the printer is blank' do
        post :fulfill_tickets, params: { through_day: through_day.to_s, printer: '' }

        expect(PrintingService).to have_received(:print_orders)
          .with(contain_exactly(annex_order.id, kiosk_order.id), batch_type: :bulk).once
      end

      it 'uses the default printer when no printer is given' do
        post :fulfill_tickets, params: { through_day: through_day.to_s }

        expect(PrintingService).to have_received(:print_orders)
          .with(contain_exactly(annex_order.id, kiosk_order.id), batch_type: :bulk).once
      end

      it 'does not queue the ticket list' do
        post :fulfill_tickets, params: { through_day: through_day.to_s, printer: 'second_counter' }

        expect(Resque).not_to have_received(:enqueue).with(TicketReservationsExport, any_args)
      end

      it 'names the date and the printer in the notice' do
        post :fulfill_tickets, params: { through_day: through_day.to_s, printer: 'second_counter' }

        expect(flash[:notice]).to eq("Tickets through #{through} sent to Second Counter")
      end

      it 'names the default printer in the notice for a blank printer' do
        post :fulfill_tickets, params: { through_day: through_day.to_s, printer: '' }

        expect(flash[:notice]).to eq("Tickets through #{through} sent to Default printer")
      end
    end

    # A printer that is down, or a venue that works from a check-in list: the
    # attendee list must still be obtainable.
    context 'when Print is pressed for a printer with no print service' do
      before { configure_printers(default_service: '') }

      def post_default_printer
        post :fulfill_tickets, params: { through_day: through_day.to_s, printer: '' }
      end

      it 'is the default printer while a named printer elsewhere has a service' do
        expect(TicketPrinters.default).not_to be_configured
        expect(TicketPrinters.named('second_counter')).to be_configured
      end

      it "queues the ticket list with the printer's order ids and the current user's id" do
        post_default_printer

        expect(Resque).to have_received(:enqueue)
          .with(TicketReservationsExport, contain_exactly(annex_order.id, kiosk_order.id), admin_user.id).once
      end

      it 'sends no order to the printer' do
        post_default_printer

        expect(PrintingService).not_to have_received(:print_orders)
      end

      it 'lists an order with nothing to print but does not send it to be fulfilled' do
        streaming = processed_order_at(annex_room)
        # A class of its own: factory classes are found by code (PASS is shared
        # by every production), so updating the order's class would change the others too.
        virtual_class = FactoryBot.create(:ticket_class, production: streaming.performance.production,
                                                         class_code: 'STREAMTLR', admission: 'virtual')
        streaming.ticket_line_items.update_all(ticket_class_id: virtual_class.id)
        expect(streaming.reload.contains_tickets?).to be(true)
        expect(streaming.contains_printable_tickets?).to be(false)
        expect(annex_order.reload.contains_printable_tickets?).to be(true)

        post_default_printer

        expect(Resque).to have_received(:enqueue)
          .with(TicketReservationsExport, contain_exactly(annex_order.id, kiosk_order.id, streaming.id), admin_user.id)
        expect(PrintingService).not_to have_received(:print_orders)
        expect(Resque).not_to have_received(:enqueue).with(PrintBatchJob, any_args)
        expect(streaming.reload.status).to eq(Order::PROCESSED)
      end

      it 'lists fulfilled orders too' do
        annex_order.update_column(:status, Order::FULFILLED)

        post_default_printer

        expect(Resque).to have_received(:enqueue)
          .with(TicketReservationsExport, contain_exactly(annex_order.id, kiosk_order.id), admin_user.id).once
      end

      it 'says the printer has no print service and that no order was fulfilled, and redirects rather than sending a CSV' do
        post_default_printer

        expect(flash[:notice]).to eq("Default printer has no print service. Your ticket list through #{through} " \
                                     "#{queued_text} No orders were fulfilled.")
        expect(response).to redirect_to(admin_reports_path)
        expect(response.media_type).not_to eq('text/csv')
      end
    end

    context 'when Download is pressed' do
      def post_download
        post :fulfill_tickets, params: { through_day: through_day.to_s, printer: 'second_counter', download_csv: 'Download' }
      end

      it 'queues the ticket list for a printer with a print service without printing' do
        post_download

        expect(Resque).to have_received(:enqueue).with(TicketReservationsExport, [studio_order.id], admin_user.id).once
        expect(PrintingService).not_to have_received(:print_orders)
      end

      it 'says the ticket list is queued, without saying nothing was fulfilled, and redirects' do
        post_download

        expect(flash[:notice]).to eq("Your ticket list for Second Counter through #{through} #{queued_text}")
        expect(response).to redirect_to(admin_reports_path)
      end

      it 'lists fulfilled orders as well as unfulfilled ones and changes no order' do
        second_studio_order = processed_order_at(studio)
        second_studio_order.update_column(:status, Order::FULFILLED)

        post_download

        expect(Resque).to have_received(:enqueue)
          .with(TicketReservationsExport, contain_exactly(studio_order.id, second_studio_order.id), admin_user.id).once
        expect([studio_order.reload.status, second_studio_order.reload.status])
          .to eq([Order::PROCESSED, Order::FULFILLED])
      end

      it 'never sends anything to PrintBatchJob' do
        post_download

        expect(Resque).not_to have_received(:enqueue).with(PrintBatchJob, any_args)
      end

      it 'queues the list for a printer with no print service without saying no order was fulfilled' do
        configure_printers(default_service: '')

        post :fulfill_tickets, params: { through_day: through_day.to_s, printer: '', download_csv: 'Download' }

        expect(Resque).to have_received(:enqueue)
          .with(TicketReservationsExport, contain_exactly(annex_order.id, kiosk_order.id), admin_user.id).once
        expect(flash[:notice]).to eq("Your ticket list for Default printer through #{through} #{queued_text}")
        expect(PrintingService).not_to have_received(:print_orders)
      end
    end

    context 'when the printer has no unfulfilled tickets' do
      before { studio_order.update_column(:status, Order::FULFILLED) }

      it 'queues nothing and says so when Print is pressed' do
        post :fulfill_tickets, params: { through_day: through_day.to_s, printer: 'second_counter' }

        expect(Resque).not_to have_received(:enqueue)
        expect(PrintingService).not_to have_received(:print_orders)
        expect(flash[:notice]).to eq("No unfulfilled tickets for Second Counter through #{through}")
        expect(response).to redirect_to(admin_reports_path)
      end

      it 'still queues the list of the fulfilled orders when Download is pressed' do
        post :fulfill_tickets, params: { through_day: through_day.to_s, printer: 'second_counter',
                                         download_csv: 'Download' }

        expect(Resque).to have_received(:enqueue).with(TicketReservationsExport, [studio_order.id], admin_user.id).once
        expect(PrintingService).not_to have_received(:print_orders)
        expect(flash[:notice]).to eq("Your ticket list for Second Counter through #{through} #{queued_text}")
      end
    end

    context 'when the printer has no reservations at all' do
      before { studio_order.update_column(:status, Order::CANCELED) }

      it 'queues nothing and says there are no reservations when Download is pressed' do
        post :fulfill_tickets, params: { through_day: through_day.to_s, printer: 'second_counter',
                                         download_csv: 'Download' }

        expect(Resque).not_to have_received(:enqueue)
        expect(PrintingService).not_to have_received(:print_orders)
        expect(flash[:notice]).to eq("No reservations for Second Counter through #{through}")
        expect(response).to redirect_to(admin_reports_path)
      end
    end

    # A venue set to the CSV list never prints; staff fulfill by hand on the order page.
    context 'with a venue set to the CSV list' do
      let!(:checklist_room) { FactoryBot.create(:venue, ticket_printer: 'csv_list') }
      let!(:checklist_order) { processed_order_at(checklist_room) }
      let(:csv_list_label) { 'CSV list (no printing)' }

      it 'queues the list for Print and sends nothing to the printer or to be fulfilled' do
        post :fulfill_tickets, params: { through_day: through_day.to_s, printer: 'csv_list' }

        expect(Resque).to have_received(:enqueue).with(TicketReservationsExport, [checklist_order.id], admin_user.id).once
        expect(PrintingService).not_to have_received(:print_orders)
        expect(Resque).not_to have_received(:enqueue).with(PrintBatchJob, any_args)
        expect(checklist_order.reload.status).to eq(Order::PROCESSED)
      end

      it 'says Print queued the list and fulfilled no order' do
        post :fulfill_tickets, params: { through_day: through_day.to_s, printer: 'csv_list' }

        expect(flash[:notice]).to eq("#{csv_list_label}: your ticket list through #{through} #{queued_text} " \
                                     'No orders were fulfilled.')
        expect(response).to redirect_to(admin_reports_path)
      end

      it 'lists fulfilled orders too' do
        checklist_order.update_column(:status, Order::FULFILLED)

        post :fulfill_tickets, params: { through_day: through_day.to_s, printer: 'csv_list' }

        expect(Resque).to have_received(:enqueue).with(TicketReservationsExport, [checklist_order.id], admin_user.id).once
      end

      it 'queues the same list for Download' do
        post :fulfill_tickets, params: { through_day: through_day.to_s, printer: 'csv_list', download_csv: 'Download' }

        expect(Resque).to have_received(:enqueue).with(TicketReservationsExport, [checklist_order.id], admin_user.id).once
        expect(flash[:notice]).to eq("Your ticket list for #{csv_list_label} through #{through} #{queued_text}")
      end

      it 'leaves the CSV list venue out of the default printer run' do
        post :fulfill_tickets, params: { through_day: through_day.to_s, printer: '' }

        expect(PrintingService).to have_received(:print_orders)
          .with(contain_exactly(annex_order.id, kiosk_order.id), batch_type: :bulk).once
      end

      it 'says there are no reservations when its venues have none' do
        checklist_order.update_column(:status, Order::CANCELED)

        post :fulfill_tickets, params: { through_day: through_day.to_s, printer: 'csv_list' }

        # Creating the order in this context enqueues its own jobs; only the list matters here.
        expect(Resque).not_to have_received(:enqueue).with(TicketReservationsExport, any_args)
        expect(Resque).not_to have_received(:enqueue).with(PrintBatchJob, any_args)
        expect(flash[:notice]).to eq("No reservations for #{csv_list_label} through #{through}")
      end
    end

    # The picker hides a printer no venue is set to; a stale form can still send it.
    context 'when no venue is set to the chosen printer' do
      before { studio.update!(ticket_printer: 'main_box_office') }

      it 'says so and queues nothing when Print is pressed' do
        post :fulfill_tickets, params: { through_day: through_day.to_s, printer: 'second_counter' }

        expect(PrintingService).not_to have_received(:print_orders)
        expect(Resque).not_to have_received(:enqueue)
        expect(flash[:notice]).to eq('No venue is set to Second Counter.')
        expect(response).to redirect_to(admin_reports_path)
      end

      it 'says so and queues nothing when Download is pressed' do
        post :fulfill_tickets, params: { through_day: through_day.to_s, printer: 'second_counter',
                                         download_csv: 'Download' }

        expect(Resque).not_to have_received(:enqueue)
        expect(flash[:notice]).to eq('No venue is set to Second Counter.')
        expect(response).to redirect_to(admin_reports_path)
      end
    end

    it 'flashes an error and queues nothing for a printer this environment does not define' do
      post :fulfill_tickets, params: { through_day: through_day.to_s, printer: 'lobby_kiosk' }

      expect(flash[:error]).to eq('Choose a ticket printer to print tickets for.')
      expect(response).to redirect_to(admin_reports_path)
      expect(PrintingService).not_to have_received(:print_orders)
      expect(Resque).not_to have_received(:enqueue)
    end
  end

  describe '#production_sales_by_performance' do
    let!(:production) { FactoryBot.create(:production) }

    it 'builds the report for the selected productions' do
      post :production_sales_by_performance, params: { report: { production_ids: [production.id.to_s] } }

      expect(response).to have_http_status(:ok)
      expect(assigns(:productions).to_a).to eq([production])
      expect(assigns(:report_title)).to eq(production.name)
    end

    it 'falls back to the legacy single production_id param' do
      post :production_sales_by_performance, params: { report: { production_id: production.id.to_s } }

      expect(assigns(:productions).to_a).to eq([production])
    end

    it 'titles a shared-festival selection with the festival name' do
      festival = FactoryBot.create(:festival, name: 'Physical Theatre Festival')
      p1 = FactoryBot.create(:production, festival: festival)
      p2 = FactoryBot.create(:production, festival: festival)

      post :production_sales_by_performance,
           params: { report: { production_ids: [p1.id.to_s, p2.id.to_s] } }

      expect(assigns(:report_title)).to eq('Physical Theatre Festival')
    end

    it 'flashes a parameter error when nothing is selected' do
      post :production_sales_by_performance, params: { report: { production_ids: [] } }

      expect(response).to redirect_to(admin_reports_path)
      expect(flash[:error]).to include('Select at least one production')
    end
  end

  describe '#resource_pull' do
    let!(:resource) { FactoryBot.create(:resourced_ticket_class, quantity: 2, changeover_minutes: 30) }
    let(:venue) { resource.venues.first }
    let(:production) { FactoryBot.create(:production, venue: venue, running_time: 90) }
    let(:show_date) { Date.current + 30.days }
    let(:performance) do
      FactoryBot.create(:performance, production: production, performance_date: show_date,
                                      performance_time: Time.parse("#{show_date} 19:00"))
    end
    let(:shadow) do
      tc = TicketClass.find_or_initialize_by(production_id: production.id,
                                             resourced_ticket_class_id: resource.id)
      tc.synced_from_resource = true
      tc.attributes = resource.shadow_attributes
      tc.save!
      tc
    end

    before do
      tca = TicketClassAllocation.find_or_create_by!(performance: performance, ticket_class: shadow)
      tca.update!(available: true)
    end

    it 'builds the pull sheet for the requested date' do
      order = TicketOrder.new(status: Order::PROCESSED, performance: performance,
                              address: FactoryBot.create(:address),
                              payment_type: FactoryBot.create(:cash_payment_type))
      order.ticket_line_items << TicketLineItem.new(ticket_class: shadow, ticket_count: 1)
      order.save!

      post :resource_pull, params: { performance_day: show_date.to_s }

      expect(response).to have_http_status(:ok)
      expect(assigns(:date)).to eq(show_date)
      expect(assigns(:report_data).first[:resource_code]).to eq(resource.class_code)
      expect(assigns(:report_data).first[:total]).to eq(1)
    end

    it 'flashes an error and redirects when no date is given' do
      post :resource_pull, params: {}

      expect(response).to redirect_to(admin_reports_path)
      expect(flash[:alert]).to be_present
    end

    it 'flashes an error and redirects for an unparseable date' do
      post :resource_pull, params: { performance_day: 'not-a-date' }

      expect(response).to redirect_to(admin_reports_path)
      expect(flash[:alert]).to be_present
    end
  end

  describe 'house management report access' do
    let(:theater)         { FactoryBot.create(:theater) }
    let(:theater_user)    { FactoryBot.create(:user, theaters: [theater]) }
    let(:box_office_user) { FactoryBot.create(:user, is_box_office_user: true) }
    let(:report_double)   { instance_double(HouseManagementReport, create: [[], []]) }

    def sign_in_as(user)
      allow(controller).to receive(:current_user).and_return(user)
    end

    it 'denies a theater user the house management seating report' do
      sign_in_as(theater_user)
      expect(HouseManagementReport).not_to receive(:new)

      post :house_management_seating, params: { performance_day: Date.current.to_s }

      expect(response).to redirect_to(root_url)
    end

    it 'denies a theater user the resource pull sheet' do
      sign_in_as(theater_user)
      expect(ResourcePullReport).not_to receive(:new)

      post :resource_pull, params: { performance_day: Date.current.to_s }

      expect(response).to redirect_to(root_url)
    end

    it 'shows a box office user the house management seating report' do
      sign_in_as(box_office_user)
      expect(HouseManagementReport).to receive(:new).with(Date.current).and_return(report_double)

      post :house_management_seating, params: { performance_day: Date.current.to_s }

      expect(response).to have_http_status(:ok)
      expect(response).to render_template(:house_management_seating)
    end

    it 'shows an administrator the house management seating report' do
      expect(HouseManagementReport).to receive(:new).with(Date.current).and_return(report_double)

      post :house_management_seating, params: { performance_day: Date.current.to_s }

      expect(response).to have_http_status(:ok)
      expect(response).to render_template(:house_management_seating)
    end

    describe 'reports index' do
      render_views

      it 'hides the house management reports from a theater user' do
        sign_in_as(theater_user)

        get :index

        expect(response).to have_http_status(:ok)
        expect(response.body).not_to include('House Management Seating Report')
        expect(response.body).not_to include('Resource Pull Sheet')
      end

      it 'lists the house management reports for a box office user' do
        sign_in_as(box_office_user)

        get :index

        expect(response.body).to include('House Management Seating Report')
        expect(response.body).to include('Resource Pull Sheet')
      end

      # The jQuery UI date picker writes the chosen date to the first element with its
      # field's id, so a shared id changes another report's date.
      it 'gives every date field its own id and points each label at a field' do
        get :index

        page = Nokogiri::HTML(response.body)
        ids = page.css('input.date_picker').pluck('id')
        expect(ids).to include('house_management_seating_performance_day', 'resource_pull_performance_day')
        expect(ids.tally.select { |_id, count| count > 1 }).to be_empty
        expect(page.css('label[for*="_date"], label[for$="_day"]').pluck('for') - ids).to be_empty
      end

      it 'shows the Print Tickets block and its Download button when no print service is configured' do
        Rails.configuration.x.tktprint = { 'service' => '' }
        expect(TicketPrinters).not_to be_configured

        get :index

        expect(response.body).to include('Print Tickets')
        expect(response.body).to include(fulfill_tickets_admin_reports_path)
        expect(response.body).to match(/<input[^>]*name="download_csv"[^>]*value="Download"|<input[^>]*value="Download"[^>]*name="download_csv"/)
      end

      describe 'the Print Tickets block' do
        let(:page) { Nokogiri::HTML(response.body) }
        let(:print_button) { page.at_css("form[action='#{fulfill_tickets_admin_reports_path}'] input[type=submit][value=Print]") }
        let(:download_button) { page.at_css("form[action='#{fulfill_tickets_admin_reports_path}'] input[name=download_csv]") }

        before { sign_in_as(box_office_user) }

        it 'shows Print and Download when a printer has a print service' do
          Rails.configuration.x.tktprint = { 'service' => 'http://user:secret@tktprint.test:3000' }
          FactoryBot.create(:venue, ticket_printer: nil)

          get :index

          expect(print_button).to be_present
          expect(download_button).to be_present
        end

        it 'shows only Download when no option can print' do
          Rails.configuration.x.tktprint = { 'service' => '' }
          FactoryBot.create(:venue, ticket_printer: nil)
          FactoryBot.create(:venue, ticket_printer: 'csv_list')

          get :index

          expect(print_button).to be_nil
          expect(download_button).to be_present
        end

        it 'offers the CSV list in the printer picker when a venue is set to it' do
          Rails.configuration.x.tktprint = { 'service' => 'http://user:secret@tktprint.test:3000' }
          FactoryBot.create(:venue, ticket_printer: nil)
          FactoryBot.create(:venue, ticket_printer: 'csv_list')

          get :index

          expect(page.css("form[action='#{fulfill_tickets_admin_reports_path}'] select#printer option")
                     .map { |o| [o.text, o['value']] })
            .to eq([['Default printer', ''], ['CSV list (no printing)', 'csv_list']])
        end

        it 'shows a callout for each printer whose last print job failed' do
          Rails.configuration.x.tktprint = {
            'service' => 'http://user:secret@tktprint.test:3000',
            'printers' => { 'second_counter' => { 'label' => 'Second Counter' } }
          }
          TicketPrintFailures.record(TicketPrinters.named('second_counter'))
          TicketPrintFailures.record(TicketPrinters.default)

          get :index

          callouts = page.css('.ticket-print-failure').map { |node| node.text.squish }
          expect(callouts.size).to eq(2)
          expect(callouts).to include(a_string_starting_with('Printing to Second Counter failed at'))
          expect(callouts).to include(a_string_starting_with('Printing to Default printer failed at'))
          expect(response.body).not_to include('secret')
        end

        it 'renders the printer status notice with its URL when some option can print' do
          Rails.configuration.x.tktprint = { 'service' => 'http://user:secret@tktprint.test:3000' }
          FactoryBot.create(:venue, ticket_printer: nil)
          expect(TicketPrinterStatus).not_to receive(:check)

          get :index

          status = page.at_css('#ticket-printer-status')
          expect(status).to be_present
          expect(status['data-url']).to eq(ticket_printer_status_admin_reports_path)
        end

        it 'renders no printer status notice when no option can print' do
          Rails.configuration.x.tktprint = { 'service' => '' }
          FactoryBot.create(:venue, ticket_printer: nil)
          FactoryBot.create(:venue, ticket_printer: 'csv_list')

          get :index

          expect(page.at_css('#ticket-printer-status')).to be_nil
        end

        it 'shows no failure callout when nothing has failed' do
          Rails.configuration.x.tktprint = { 'service' => 'http://user:secret@tktprint.test:3000' }

          get :index

          expect(page.css('.ticket-print-failure')).to be_empty
        end
      end
    end
  end

  describe 'GET #ticket_printer_status' do
    let(:service) { 'http://user:secret@tktprint.test:3000' }
    let(:json) { response.parsed_body }

    before do
      Rails.configuration.x.tktprint = {
        'service' => service,
        'printers' => { 'main_box_office' => { 'label' => 'Main Box Office' } }
      }
      FactoryBot.create(:venue, ticket_printer: 'main_box_office')
      FactoryBot.create(:venue, ticket_printer: 'csv_list')
    end

    def sign_in_as(user)
      allow(controller).to receive(:current_user).and_return(user)
    end

    # No stub below the HTTP layer: the action, the helper it calls and
    # TicketPrinterStatus all run for real.
    def stub_print_service(code)
      http = instance_double(Net::HTTP, :use_ssl= => nil, :open_timeout= => nil, :read_timeout= => nil,
                                        :write_timeout= => nil)
      if code == :refused
        allow(http).to receive(:request).and_raise(Errno::ECONNREFUSED)
      else
        allow(http).to receive(:request).and_return(instance_double(Net::HTTPResponse, code: code, body: ''))
      end
      allow(Net::HTTP).to receive(:new).and_return(http)
    end

    it 'returns a message for each printer whose service does not answer' do
      stub_print_service(:refused)

      get :ticket_printer_status, format: :json

      expect(response).to have_http_status(:ok)
      expect(response.media_type).to eq('application/json')
      expect(json).to eq('problems' => ['Main Box Office is not responding. Use Download to get the ticket list.'])
    end

    it 'returns a password message for a service that rejects the password' do
      stub_print_service('401')

      get :ticket_printer_status, format: :json

      expect(json['problems']).to eq(
        ["Main Box Office rejected Stagemgr's password. Check its service in config/ticket_print.yml. " \
         'Use Download to get the ticket list.']
      )
    end

    it 'returns no problems when every service answers' do
      stub_print_service('404')

      get :ticket_printer_status, format: :json

      expect(json).to eq('problems' => [])
    end

    it 'never returns the service URL or its password' do
      stub_print_service(:refused)

      get :ticket_printer_status, format: :json

      expect(response.body).not_to include('secret', 'tktprint.test')
    end

    it 'answers a box office user' do
      sign_in_as(FactoryBot.create(:user, is_box_office_user: true))
      stub_print_service('404')

      get :ticket_printer_status, format: :json

      expect(response).to have_http_status(:ok)
      expect(json).to eq('problems' => [])
    end

    it 'denies a theater user and contacts no print service' do
      sign_in_as(FactoryBot.create(:user, theaters: [FactoryBot.create(:theater)]))
      expect(TicketPrinterStatus).not_to receive(:check)

      get :ticket_printer_status

      expect(response).to redirect_to(root_url)
    end
  end

  describe 'an inline CSV report' do
    def debug_file
      path = '/tmp/debug.csv'
      File.exist?(path) ? [File.mtime(path), File.binread(path)] : :absent
    end

    it 'sends the CSV and leaves no copy in /tmp/debug.csv' do
      before = debug_file

      post :daily_box_office_receipts, params: { start_day: '2025-03-10', end_day: '2025-03-12', download_csv: '1' }

      expect(response).to have_http_status(:ok)
      expect(response.media_type).to eq('text/csv')
      expect(response.headers['Content-Disposition']).to include('attachment; filename="daily_boxoffice_receipts.csv"')
      expect(CSV.parse(response.body).first).to eq(assigns(:headers).map(&:to_s))
      expect(debug_file).to eq(before)
    end
  end

  describe '#daily_box_office_receipts' do
    # One payment was entered on 3/12 but processed on 3/10, and one processed
    # with another at the same moment has the higher id but the earlier
    # created_at: rows still follow processed_on, then id.
    it 'sorts payments by processed date then id with one total row per day' do
      order = FactoryBot.create(:ticket_order, :for_a_pair_of_tickets)
      cash = FactoryBot.create(:cash_payment_type)
      at = ->(day, hour) { Time.zone.local(2025, 3, day, hour) }
      [[at[10, 12], at[10, 12], 1], [at[11, 12], at[11, 12], 2], [at[12, 12], at[12, 12], 4],
       [at[10, 13], at[12, 18], 8], [at[11, 12], at[10, 9], 16]].each do |processed_on, created_at, amount|
        FactoryBot.create(:cash_payment, order: order, payment_type: cash, amount: amount, processed_on: processed_on)
                  .update_columns(created_at: created_at)
      end
      expect(Payment.where(order_id: order.id, type: 'CashPayment').count).to eq(5)

      post :daily_box_office_receipts, params: { start_day: '2025-03-10', end_day: '2025-03-12', download_csv: '1' }

      rows = assigns(:report_data).map do |row|
        summary = row[:display_class] == :report_summary_row
        summary ? [row[:processed_on], row['Cash'].to_f] : row['Cash'].to_f
      end
      expect(rows).to eq([1.0, 8.0, ['03/10/2025', 9.0], 2.0, 16.0, ['03/11/2025', 18.0], 4.0, ['03/12/2025', 4.0]])
    end
  end
end
