require 'csv'

class Admin::ReportsController < Admin::ApplicationController
  # resource_pull authorizes itself against the existing :house_management_reports
  # ability (see below) rather than adding a new ability action.
  authorize_resource except: :resource_pull
  # filter_access_to :trg_dump,:index

  include Admin::ReportsHelper
  include ReportProcessor

  helper_method :tidy_output

  # GET /admin/reports
  # GET /admin/reports.xml
  def index
    @generated_reports = FileStore.where('worker = ? and user_id = ?', FileStore::REPORT,
                                         current_user.id).order('created_at desc')
    @generated_reports.select { |r| r.datafile.attached? }

    respond_to do |format|
      format.html # index.html.erb
    end
  end

  # GET /admin/reports/1
  # GET /admin/reports/1.xml
  def show
    respond_to do |format|
      format.html # show.html.erb
      format.xml { render xml: @admin_report }
    end
  end

  # GET /admin/reports/new
  # GET /admin/reports/new.xml
  def new
    @admin_report = Admin::Report.new

    respond_to do |format|
      format.html # new.html.erb
      format.xml { render xml: @admin_report }
    end
  end

  # GET /admin/reports/1/edit
  def edit
    @admin_report = Admin::Report.find(params[:id])
  end

  def weekly_box_office
    @week_ending = Date.parse(params[:report][:week_ending])
    @headers, @report_data = build_weekly_box_office(@week_ending)
    if params['download_csv'].nil?
      respond_to do |format|
        format.html
      end
    else
      send_report_as_csv('weekly_box_office', @headers, @report_data)
    end
  end

  def flexpass_sales
    dates = parse_date_params(starting_date: params[:starting_date], ending_date: params[:ending_date])
    @starting_date = dates[:starting_date].at_beginning_of_month
    @ending_date = dates[:ending_date].at_end_of_month
    flex_pass_offer_ids = offer_ids_param(:flex_pass_offer_ids, 'flex_pass')

    # Selected offer names for the view's footnote
    @flex_pass_offer_names = FlexPassOffer.where(id: flex_pass_offer_ids)
                                          .order(:name).pluck(:name).join(', ').presence

    process_report(
      report_class: FlexPassUsageReport,
      report_params: [@starting_date, @ending_date, flex_pass_offer_ids, nil],
      job_class: FlexPassUsageExport,
      job_params: [@starting_date, @ending_date, flex_pass_offer_ids],
      csv_filename: 'flexpass_sales',
      timeout: 60.seconds
    )
  end

  def daily_box_office_receipts
    @start_day = Date.parse(params[:start_day])
    @end_day = Date.parse(params[:end_day])

    # Swap dates if start date is after end date
    @start_day, @end_day = @end_day, @start_day if @start_day > @end_day

    # Override default max range - this report has 31-day limit
    days_span = (@end_day - @start_day).to_i
    if days_span > 31
      flash[:error] = 'You can only pull up to one month at a time'
      redirect_to admin_reports_path and return
    end

    @headers, @report_data = build_daily_box_office_receipts(@start_day, @end_day, !params['download_csv'].nil?)

    if params['download_csv'].nil?
      respond_to do |format|
        format.html
      end
    else
      send_report_as_csv('daily_boxoffice_receipts', @headers, @report_data)
    end
  end

  def donations_total
    @start_day = Date.parse(params[:start_day])
    @end_day = Date.parse(params[:end_day])
    if @start_day > @end_day
@start_day, @end_day = @end_day, @start_day
    end
    @headers, @report_data = build_donation_totals_dump(@start_day, @end_day, !params['download_csv'].nil?)
    if params['download_csv'].nil?
      respond_to do |format|
        format.html
      end
    else
      send_report_as_csv('donations_total', @headers, @report_data)
    end
  end

  def mine_customer_data
    minimum_attended = params[:minimum_attended].to_i || 0
    minimum_revenue = params[:minimum_revenue].to_f || 0.0
    start_day = params[:from_day].to_date
    required_theaters = if params[:required_theaters].nil?
                          []
                        else
                          params[:required_theaters].map { |t| t.to_i }
                        end
    Resque.enqueue(TrgMinedExport, minimum_attended, minimum_revenue, start_day, required_theaters, current_user.id,
                   current_user.theater_ids)
    flash[:notice] = 'Your export is queued for generation. You\'ll receive notification when the process is complete.'
    redirect_to admin_reports_path
  end

  def house_management_seating
    @date = params[:performance_day].to_date
    report = HouseManagementReport.new(@date)
    @headers, @report_data = report.create
    respond_to do |format|
      format.html
    end
  end

  # Staff pull sheet: which shared equipment (ResourcedTicketClass device
  # pools) needs to be pulled/prepped for a given performance date, and for
  # whom. Gated on the same ability as house_management_seating (see
  # authorize_resource except: above) rather than a new ability action.
  def resource_pull
    authorize! :house_management_reports, Report
    if params[:performance_day].blank?
      flash[:alert] = 'Please provide a performance date.'
      redirect_to admin_reports_path and return
    end

    @date = params[:performance_day].to_date
    report = ResourcePullReport.new(@date)
    @headers, @report_data = report.create
    respond_to do |format|
      format.html
    end
  rescue ArgumentError
    flash[:alert] = 'Please provide a valid performance date.'
    redirect_to admin_reports_path
  end

  # Exports production attendees segmented for TRG Arts. Includes email opt-in attendees.
  # NOTE: left single-production intentionally — the TRG segmentation logic is
  # per-production and not trivially multi-production; the attendee/sales reports
  # cover the multi-production/festival case.
  def trg_dump
    production = Production.find(params[:report][:production_id])
    Resque.enqueue(TrgProductionAttendeeExportJob, production.nil? ? 0 : production.id, current_user.id,
                   can?(:view_email, Address), current_user.theater_ids)
    flash[:notice] = 'Your export is queued for generation. You\'ll receive notification when the process is complete.'
    redirect_to admin_reports_path
  end

  # Trg Export by attended date.  Includes
  def attended_dump
    starting_date = params[:starting_date].to_date
    ending_date = params[:ending_date].to_date

    Resque.enqueue(AttendedMailingListExport, starting_date, ending_date, current_user.id, current_user.theater_ids)
    flash[:notice] = 'Your export is queued for generation. You\'ll receive notification when the process is complete.'
    redirect_to admin_reports_path
  end

  # Trg Export of patrons whose first-ever attendance falls on or after the given date.
  def first_time_attendees
    if params[:starting_date].blank?
      flash[:alert] = 'Please provide a "First Attendance On or After" date.'
      redirect_to admin_reports_path and return
    end

    starting_date = params[:starting_date].to_date
    Resque.enqueue(FirstTimeAttendeeExport, starting_date, current_user.id, current_user.theater_ids)
    flash[:notice] = 'Your export is queued for generation. You\'ll receive notification when the process is complete.'
    redirect_to admin_reports_path
  end

  # Donations credited to one theater the user may read. DonorListExport
  # makes the same test again when it runs.
  def donation_dump
    dates = parse_date_params(starting_date: params[:starting_date_donor], ending_date: params[:ending_date_donor])
    theater = readable_theaters.find(params[:theater_id])

    Resque.enqueue(DonorListExport, dates[:starting_date], dates[:ending_date], theater.id, current_user.id,
                   current_user.theater_ids)
    flash[:notice] = "Your export is queued for generation. You'll receive notification when the process is complete."
    redirect_to admin_reports_path
  end

  # Prints one ticket printer's unfulfilled tickets at a time, never every
  # printer at once: a printer is a box office, and someone has to stand at it
  # to watch the job. Download queues the list of every reservation for the
  # printer's venues, fulfilled or not, as a report (TicketReservationsExport) and
  # changes no order: the emergency path when a printer is down. Print on the
  # CSV list, or on a printer with no print service, queues that same list
  # and nothing else; staff mark orders fulfilled by hand on the order page.
  def fulfill_tickets
    @through_day = params[:through_day].to_date
    printer = fulfill_printer
    if printer.nil?
      flash[:error] = 'Choose a ticket printer to print tickets for.'
      return redirect_to admin_reports_path
    end

    flash[:notice] = if params[:download_csv].present? || !printer.configured?
                       queue_reservation_list(printer)
                     else
                       print_unfulfilled_tickets(printer)
                     end
    redirect_to admin_reports_path
  end

  # GET: JSON for the Reports page, which asks after it loads so a print
  # service that does not answer never slows the page. Messages only, never
  # a service URL.
  def ticket_printer_status
    render json: { problems: ticket_printer_status_messages }
  end

  def production_sales_by_performance
    # New multi-select param, with a fallback to the legacy single production_id
    # (older bookmarks / per-production "Sales" links).
    production_ids = production_ids_param(:production_ids)
    production_ids = production_ids_param(:production_id) if production_ids.empty?
    raise ReportProcessor::ParameterError, 'Select at least one production' if production_ids.empty?

    @productions = Production.where(id: production_ids)
    @report_title = productions_report_title(@productions)
    report = SalesByPerformanceReport.new(@productions.to_a, !params['download_csv'].nil?)
    @headers, @report_data = report.create
    if params['download_csv'].nil?
      respond_to do |format|
        format.html
      end
    else
      send_report_as_csv('production_totals', @headers, @report_data)
    end
  end

  def royalty_report
    @production = Production.accessible_by(current_ability, :read).find(params[:report][:production_id])
    report = RoyaltyReport.new([@production], !params['download_csv'].nil?)
    @headers, @report_data = report.create
    if params['download_csv'].nil?
      respond_to do |format|
        format.html
      end
    else
      send_report_as_csv('royalty_report', @headers, @report_data)
    end
  end

  def membership_usage
    if params[:membership_offer_id].present?
      # Legacy single-offer path (per-offer "Usage" link): the date range
      # spans the offer's whole payment history.
      @membership_offer = MembershipOffer.find(params[:membership_offer_id])
      membership_offer_ids = [@membership_offer.id]
      first_payment, last_payment = @membership_offer.usage_date_range
      @starting_date = (first_payment || Date.current).to_date.at_beginning_of_month
      @ending_date = (last_payment || Date.current).to_date.at_end_of_month
    else
      membership_offer_ids = offer_ids_param(:membership_offer_ids, 'membership')
      dates = parse_date_params(starting_date: params[:starting_date], ending_date: params[:ending_date])
      @starting_date = dates[:starting_date].at_beginning_of_month
      @ending_date = dates[:ending_date].at_end_of_month
    end
    @membership_offer_names = MembershipOffer.where(id: membership_offer_ids)
                                             .order(:name).pluck(:name).join(', ').presence

    # Never report the current, still-incomplete month (matches the report's own cap).
    last_reportable_month_end = Date.current.at_beginning_of_month - 1.day
    @ending_date = [@ending_date, last_reportable_month_end].min

    process_report(
      report_class: MembershipUsageReport,
      report_params: [@starting_date, @ending_date, nil, membership_offer_ids],
      job_class: MembershipUsageExport,
      job_params: [@starting_date, @ending_date, membership_offer_ids],
      csv_filename: 'membership_usage',
      timeout: 120.seconds
    )
  end

  def membership_export
    @starting_date = params[:starting_date].to_date.at_beginning_of_month
    @ending_date = params[:ending_date].to_date.at_end_of_month
    trg_lists = params[:trg_lists]
    membership_offer_ids = offer_ids_param(:membership_offer_ids, 'membership')

    Resque.enqueue(MembershipOrderMailingListExport, @starting_date, @ending_date, trg_lists,
                   membership_offer_ids, current_user.id, current_user.theater_ids)
    flash[:notice] = "Your export is queued for generation. You'll receive notification when the process is complete."
    redirect_to admin_reports_path
  end

  def flex_pass_patron_report
    dates = parse_date_params(starting_date: params[:starting_date], ending_date: params[:ending_date])
    @starting_date = dates[:starting_date]
    @ending_date = dates[:ending_date]
    flex_pass_offer_ids = offer_ids_param(:flex_pass_offer_ids, 'flex_pass')

    # Selected offer names for the view's footnote
    @flex_pass_offer_names = FlexPassOffer.where(id: flex_pass_offer_ids)
                                          .order(:name).pluck(:name).join(', ').presence

    process_report(
      report_class: FlexPassPatronReport,
      report_params: [@starting_date, @ending_date, flex_pass_offer_ids, nil],
      job_class: FlexPassPatronReportJob,
      job_params: [@starting_date, @ending_date, flex_pass_offer_ids],
      csv_filename: 'flex_pass_patron_report',
      timeout: 60.seconds
    )
  end

  # The Production Attendees export, for productions the user may read.
  # ProductionAttendeeExport narrows the list again when it runs.
  def order_dump
    production_ids = production_ids_param(:production_ids)
    raise ReportProcessor::ParameterError, 'Select at least one production' if production_ids.empty?

    Resque.enqueue(ProductionAttendeeExport, production_ids, can?(:view_email, Address), current_user.id)
    flash[:notice] = "Your export is queued for generation. You'll receive notification when the process is complete."
    redirect_to admin_reports_path
  end

  # POST /admin/reports
  # POST /admin/reports.xml
  def create
    @admin_report = Admin::Report.new(params[:admin_report])

    respond_to do |format|
      if @admin_report.save
        format.html { redirect_to(@admin_report, success: 'Report was successfully created.') }
        format.xml { render xml: @admin_report, status: :created, location: @admin_report }
      else
        format.html { render action: 'new' }
        format.xml { render xml: @admin_report.errors, status: :unprocessable_entity }
      end
    end
  end

  # PUT /admin/reports/1
  # PUT /admin/reports/1.xml
  def update
    @admin_report = Admin::Report.find(params[:id])

    respond_to do |format|
      if @admin_report.update(params[:admin_report])
        format.html { redirect_to(@admin_report, success: 'Report was successfully updated.') }
        format.xml { head :ok }
      else
        format.html { render action: 'edit' }
        format.xml { render xml: @admin_report.errors, status: :unprocessable_entity }
      end
    end
  end

  # DELETE /admin/reports/1
  # DELETE /admin/reports/1.xml
  def destroy
    @admin_report = Admin::Report.find(params[:id])
    @admin_report.destroy

    respond_to do |format|
      format.html { redirect_to(admin_reports_url) }
      format.xml { head :ok }
    end
  end

  private

  # Narrows a request-supplied array of offer ids to Active offers the
  # current user may report on; an empty result means "no restriction".
  def offer_ids_param(key, kind)
    OfferSearch.new(current_ability, kind).permitted_ids(params[key])
  end

  # Narrows request-supplied production ids (from report[<key>] / [<key>][])
  # to productions the current user may report on; drops everything else.
  def production_ids_param(key)
    ProductionSearch.new(current_ability, 'reports').permitted_ids(params.dig(:report, key))
  end

  # Display title for a multi-production report: the single name, the shared
  # festival name when every production belongs to one festival, else generic.
  def productions_report_title(productions)
    return productions.first.name if productions.one?

    festival_ids = productions.map(&:festival_id).uniq
    if festival_ids.length == 1 && festival_ids.first.present?
      Festival.find(festival_ids.first).name
    else
      'Selected Productions'
    end
  end

  def send_report_as_csv(title, headers, data)
    csv_string = CSV.generate do |csv|
      csv << headers
      data.each do |r|
        csv << headers.map { |h| Admin::ReportsHelper.tidy_output(r[h]) } unless r.nil?
      end
    end
    send_data csv_string, type: 'text/csv', filename: "#{title}.csv", disposition: 'attachment'
  end

  # The printer the Print Tickets report prints for: the named printer (or
  # the CSV list) whose handle is params[:printer], or the default printer
  # when it is blank. nil when it names no printer this environment defines.
  def fulfill_printer
    return TicketPrinters.default if params[:printer].blank?

    TicketPrinters.named(params[:printer])
  end

  def fulfill_through_text
    @through_day.to_formatted_s(:numeric_date)
  end

  # Queues the list of every reservation for printer's venues and returns the
  # flash text. Never fulfills anything.
  def queue_reservation_list(printer)
    return no_venue_text(printer) unless TicketPrinters.venues_for(printer).exists?

    order_ids = TicketReservationsReport.list_order_ids(@through_day, printer)
    return "No reservations for #{printer.label} through #{fulfill_through_text}" if order_ids.empty?

    queue_ticket_reservations(order_ids)
    "#{reservation_list_preamble(printer)}#{ticket_reservations_queued_text}#{reservation_list_suffix(printer)}"
  end

  def reservation_list_preamble(printer)
    through = fulfill_through_text
    if params[:download_csv].present?
      "Your ticket list for #{printer.label} through #{through} "
    elsif printer.csv_list?
      "#{printer.label}: your ticket list through #{through} "
    else
      "#{printer.label} has no print service. Your ticket list through #{through} "
    end
  end

  # Print that falls back to the list says so, since staff expect Print to
  # fulfill.
  def reservation_list_suffix(printer)
    params[:download_csv].present? || printer.configured? ? '' : ' No orders were fulfilled.'
  end

  # Prints printer's unfulfilled paper tickets and returns the flash text.
  def print_unfulfilled_tickets(printer)
    return no_venue_text(printer) unless TicketPrinters.venues_for(printer).exists?

    order_ids = TicketReservationsReport.order_ids(@through_day, printer)
    return "No unfulfilled tickets for #{printer.label} through #{fulfill_through_text}" if order_ids.empty?

    queue_bulk_printing(order_ids)
    "Tickets through #{fulfill_through_text} sent to #{printer.label}"
  end

  # A printer no venue uses: the picker hides it, so only a stale form or a
  # hand-built request gets here.
  def no_venue_text(printer)
    "No venue is set to #{printer.label}."
  end

  # The Print Tickets report's list goes to the report queue like any other
  # export. Ids and the user id only: never the printer or its service URL.
  def queue_ticket_reservations(order_ids)
    Resque.enqueue(TicketReservationsExport, order_ids, current_user.id)
  end

  def ticket_reservations_queued_text
    "is queued for generation. You'll receive notification when the process is complete."
  end

  def queue_bulk_printing(order_ids)
    batch_ids = PrintingService.print_orders(order_ids, batch_type: :bulk)
    logger.info("Queued #{order_ids.length} orders for printing in batch #{batch_ids.join(', ')}")
  end

  def build_production_sales_by_performance(productions, include_classes = true, perfs = nil)
    report = SalesByPerformanceReport.new(productions.map do |prod|
      prod.id
    end, include_classes, perfs.nil? ? nil : perfs.map do |perf|
                            perf.id
                          end)
    report.create
  end

  def build_weekly_box_office(week_ending)
    performances = Performance.where('performance_date >= ? and performance_date <= ? and exists (select * from productions where production_id = productions.id)',
                                     week_ending.beginning_of_week, week_ending.end_of_week)
    productions = performances.map { |p| p.production }.uniq
    report = SalesByPerformanceReport.new(productions.map { |prod| prod.id }, false, performances.map do |perf|
      perf.id
    end)
    report.create
  end

  def grab_from_date_select(field_name, params)
    Date.new(params["#{field_name}(1i)"].to_i,
             params["#{field_name}(2i)"].to_i,
             params["#{field_name}(3i)"].to_i)
  end

  # columns_for_orders
  #
  # utility to generate internal list of keys for report generation
  #
  # @param build_for_dumpfile True if exporting to file
  # @param include_emails Include emails if user has permissions.  Defaults to false
  #
  # @return array of keys common to orders

  def payment_bucket(payment)
    if payment.payment_type.nil?
      payment.class.to_s[0..-8]
    else
      payment.payment_type.display_name
    end
  end

  protected

  def build_daily_box_office_receipts(start_day, end_day, build_for_dumpfile = false)
    report = []
    day_total = {}
    zero_dollars = Money.new(0)
    keys = OrderReport.columns_for_orders(build_for_dumpfile,
                                          can?(:view_email, Address)) - [:order_date] + [:processed_on]

    current_date = start_day - 1.week

    # One day-total row per day depends on this order: a total is emitted each
    # time processed_on's date changes between consecutive rows.
    payments = Payment.reorder(:processed_on, :id).where('processed_on >=:start_day and processed_on < :end_day',
                                                         { start_day: start_day.to_time(:local),
                                                           end_day: (end_day + 1.day).to_time(:local) })

    # Pre-collect all payment types for this date range
    payment_types = []
    payments.each do |p|
      bucket = payment_bucket(p)
      payment_types << bucket unless payment_types.include?(bucket)
    end
    payment_types.sort!

    payments.each do |p|
      c_day = p.processed_on.to_formatted_s(:default)
      if c_day != current_date
        current_date = c_day
        report << day_total unless day_total.empty?
        day_total = {}
        day_total[:processed_on] = c_day
        day_total[:display_class] = :report_summary_row
      end
      amt = p.amount.nil? ? zero_dollars : p.amount.to_money
      bucket = payment_bucket(p)
      if day_total[bucket].nil?
        day_total[bucket] = amt
      else
        day_total[bucket] += amt
      end

      next unless build_for_dumpfile

      row = OrderReport.create_hash_from_order_fields(p.order)

      # Initialize all payment type columns to zero
      payment_types.each { |pt| row[pt] = zero_dollars }
      # Set the actual payment amount for this payment type
      row[bucket] = amt
      row[:display_class] = :report_detail_row
      report << row
    end
    keys += payment_types
    report << day_total
    [keys, report]
  end

  def build_donation_totals_dump(start_day, end_day, _build_for_dumpfile = false)
    orders = DonationOrder.joins(:theater, :payments).includes(%i[theater payments]).where(
      'orders.status in (?) and orders.created_at >= ? and orders.created_at < ?', Order::SETTLED_STATUSES, start_day, end_day + 1.day
    )
    reportdata = []
    theater_ids = orders.pluck(:theater_id).uniq
    theaters = Theater.find(theater_ids)
    theater_hash = theaters.to_h do |theater|
                     [theater.id, { theater: theater.name, total_amount: Money.new(0), processing_fee: Money.new(0), due: Money.new(0) }]
                   end
    orders.each do |o|
      theater_hash[o.theater_id][:total_amount] += Money.new(o.total_paid * 100.0)
      theater_hash[o.theater_id][:processing_fee] += Money.new(o.processing_fee * 100.0)
      theater_hash[o.theater_id][:due] += Money.new((o.total_paid - o.processing_fee) * 100.0)
    end
    theater_hash.each_value do |row|
      reportdata << { theater: row[:theater], total_amount: row[:total_amount], processing_fee: row[:processing_fee],
                      due: row[:due] }
    end
    [%i[theater total_amount processing_fee due], reportdata]
  end
end
