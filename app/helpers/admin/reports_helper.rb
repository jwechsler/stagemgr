require 'csv'

module Admin::ReportsHelper
  TRG_IMPORT_HEADERS = %i[FirstName LastName FullName CompanyName Email Address1 Address2
                          Address3 City State Zip HomePhone BusinessPhone ClientPatronID]

  # [label, handle] options for the Print Tickets printer picker: the named
  # printers in file order, then the default printer (handle ''), then the
  # CSV list, each only when some venue prints on it. A named or default
  # printer with no service says so, since choosing it queues the list
  # instead of printing.
  def ticket_printer_options
    venue_handles = Venue.distinct.pluck(:ticket_printer)
    options = TicketPrinters.all.select { |printer| venue_handles.include?(printer.handle) }
                                .map { |printer| [ticket_printer_option_label(printer), printer.handle] }
    default = TicketPrinters.default
    options << [ticket_printer_option_label(default), ''] if TicketPrinters.venues_for(default).exists?
    csv_list = TicketPrinters.csv_list
    options << [csv_list.label, csv_list.handle] if TicketPrinters.venues_for(csv_list).exists?
    options
  end

  def ticket_printer_option_label(printer)
    printer.configured? ? printer.label : "#{printer.label} (CSV download)"
  end

  # True when some picker option sends tickets to a print service, so the
  # Print button has something to do.
  def ticket_printer_options_can_print?(options)
    ticket_printing_handles(options).any?
  end

  # The handles among the picker options that send tickets to a print
  # service ('' is the default printer). The page asks to confirm
  # fulfilling only for these; the others queue the list.
  def ticket_printing_handles(options)
    options.map(&:last).select { |handle| TicketPrinters.find(handle).configured? }
  end

  # One line per picker printer whose print service is not answering or
  # rejects the password (TicketPrinterStatus). Contacts every service, so
  # only the JSON endpoint the Reports page calls after loading uses it.
  def ticket_printer_status_messages
    printers = ticket_printer_options.map { |_label, handle| TicketPrinters.find(handle) }
    TicketPrinterStatus.check(printers).filter_map(&:message)
  end

  # One line per printer whose most recent print job failed, newest first.
  def ticket_print_failure_messages
    TicketPrintFailures.current.map do |failure|
      "Printing to #{failure.printer.label} failed at #{ticket_print_failure_time(failure.failed_at)}. " \
        'Use Download to get the ticket list. This notice clears when a print job to that printer succeeds.'
    end
  end

  # The time alone today; date and time otherwise (a failure from last night).
  def ticket_print_failure_time(time)
    clock = time.to_formatted_s(:hour_min).strip
    return clock if time.to_date == Date.current

    "#{time.to_date.to_formatted_s(:numeric_date)} #{clock}"
  end

  def select_week_of
    c_week = 16.weeks.ago.to_date
    s = []
    until c_week > Date.current
      s << WeekSelect.new(c_week)
      c_week += 1.week
    end
    s.sort! { |d1, d2| d2.value <=> d1.value }
  end

  def self.tidy_output(f)
    if f.is_a?(Time)
      f.to_formatted_s(:hour_min)
    else
      f
    end
  end

  def self.safe_title(title)
    title.gsub(%r{[/()'" ]}, '_')
  end

  def self.save_report_as_csv(file_path, headers, data, filestore = nil)
    csv_string = CSV.generate do |csv|
      csv << headers
      data.each do |r|
        csv << headers.map { |h| tidy_output(r[h]) } unless r.nil?
      end
    end
    f = File.new(file_path, 'w')
    f.puts(csv_string)
    f.close
    return if filestore.nil?

    filestore.datafile.attach(io: File.open(file_path), filename: File.basename(file_path),
                              content_type: 'text/plain')
    filestore.worker = FileStore::REPORT
    filestore.save
    File.delete(file_path)
  end

  def self.attendees_on_email_list(production)
    attendees_on_email_list_for_productions([production])
  end

  # Union of MyEmma attendee-group members across many productions. Returns
  # { email_downcased => MyEmma::Member }. Empty when MyEmma is disabled or no
  # production resolves to a group id. Dedupes Emma group ids so each group is
  # fetched once even when several productions share a theater-level fallback
  # group (see Production#use_myemma_attendee_group).
  def self.attendees_on_email_list_for_productions(productions)
    return {} if MyEmma.disabled?

    group_ids = Array(productions)
                .filter_map { |p| p&.use_myemma_attendee_group.presence }
                .uniq
    return {} if group_ids.empty?

    members_by_email = {}
    group_ids.each do |gid|
      emma_group_members(gid).each do |m|
        members_by_email[m.email.downcase] = m unless m.email.nil?
      end
    end
    members_by_email
  end

  # An Emma group's members, or none when Emma no longer has the group: Group.find
  # then answers an empty Group (no id, no counts), not nil, and #members raises.
  def self.emma_group_members(group_id)
    grp = MyEmma::Group.find(group_id)
    return grp.members if grp&.member_group_id.present?

    Rails.logger.warn("[MyEmma] attendee group #{group_id} not found in Emma; treating it as having no members")
    []
  end

  def self.trg_hash(address)
    Hash[FirstName: address.first_name, LastName: address.last_name,
         FullName: address.full_name, CompanyName: '',
         Email: address.email, Address1: address.line1,
         Address2: address.line2, Address3: '',
         City: address.city, State: address.state,
         Zip: address.zipcode,
         HomePhone: address.phone, BusinessPhone: '',
         ClientPatronID: address.sf_contact_id ]
  end

  def self.build_new_trg_dump(season)
    productions = Production.find_all_by_season(season)

    headers = %i[FirstName LastName FullName CompanyName Email Address1 Address2
                 Address3 City State Zip HomePhone BusinessPhone ClientPatronID]

    master_lists = Hash['MEM' => [], 'BLDG' => [], 'DNT' => []]
    productions.each do |production|
      season_tag = production.season.to_i + 1
      additional_attendees = production.addresses
      orders = TicketOrder.includes(:address, :payments, :theater, { performance: :production }).where(performances: { production_id: production.id })

      reports = Hash['ALL' => [],
                     'MEM' => [],
                     'STB' => [],
                     'EMA' => [],
                     'REN' => [],
                     'CMP' => []]

      orders.each do |order|
        next if order.address.nil?

        hash = trg_hash(order.address)
        buyer_type = if order.paid_with_membership?
                       'MEM'
                     elsif order.theater.producing?
                       order.all_tickets_complimentary? ? 'CMP' : 'STB'
                     else
                       'REN'
                     end
        # members_by_email.delete(hash[:Email].downcase) unless hash[:Email].nil?

        hash[:Email] = nil unless can?(:view_email, Address)
        master_lists['BLDG'] << hash # Add to season master list
        master_lists[production.theater.name] = [] unless master_lists.key?(production.theater.name)
        master_lists[production.theater.name] << hash
        reports['ALL'] << hash
        reports[buyer_type] << hash
      end
      additional_attendees.each do |member_record|
        hash = trg_hash(member_record)
        master_lists['BLDG'] << hash
        master_lists[production.theater.name] = [] unless master_lists.key?(production.theater.name)
        master_lists[production.theater.name] << hash
        reports[production.theater.producing? ? 'ALL' : 'REN'] << hash
        reports['EMA'] << hash
      end

      # now, output the various production reports
      reports.each_key do |key|
        unless reports[key].empty?
          file_name = "/tmp/#{season_tag}_#{key}_#{safe_title(production.name)}.csv"
          Report.save_report_as_csv(file_name, headers, reports[key])
        end
      end
    end

    member_orders = MembershipOrder.includes(:address)

    member_orders.each do |order|
      hash = trg_hash(order.address)
      master_lists['MEM'] << hash
      master_lists['DNT'] << hash
    end

    # output the master lists

    master_lists.each_key do |key|
      file_name = "/tmp/#{season}_#{key.tr(' ', '_')}.csv"
      Report.save_report_as_csv(file_name, headers, master_lists[key])
    end
  end
end
