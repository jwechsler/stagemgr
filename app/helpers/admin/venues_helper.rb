# View helpers for the admin Venues pages. The ticket printer names are
# prefixed with venue_ because every helper is loaded into every view and
# Admin::ReportsHelper already defines ticket_printer_options.
module Admin::VenuesHelper
  VENUE_TICKET_PRINTER_HINT = 'Printers are defined in config/ticket_print.yml. CSV list means nothing prints ' \
                              'for this venue; staff work from the Print Tickets list.'.freeze

  # [label, handle] pairs for the Ticket printer select: the default printer
  # (blank), every named printer, the CSV list (always offered, since a venue
  # may work from a checklist whatever the file defines), and the venue's
  # stored handle when this environment does not define it, so saving the
  # form keeps it.
  def venue_ticket_printer_options(venue)
    options = [[TicketPrinters::DEFAULT_LABEL, '']]
    options += TicketPrinters.all.map { |printer| [printer.label, printer.handle] }
    options << [TicketPrinters::CSV_LIST_LABEL, TicketPrinters::CSV_LIST_HANDLE]
    handle = venue.ticket_printer
    options << [unconfigured_venue_ticket_printer_label(handle), handle] if handle.present? && TicketPrinters.named(handle).nil?
    options
  end

  # The venue's printer as the show page and the venues list read it.
  def venue_ticket_printer_label(venue)
    handle = venue.ticket_printer
    return TicketPrinters::DEFAULT_LABEL if handle.blank?

    TicketPrinters.named(handle)&.label || unconfigured_venue_ticket_printer_label(handle)
  end

  def unconfigured_venue_ticket_printer_label(handle)
    "#{handle} (not configured here — prints to the default)"
  end
end
