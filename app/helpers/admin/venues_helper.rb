# View helpers for the admin Venues pages. The ticket printer names are
# prefixed with venue_ because every helper is loaded into every view and
# Admin::ReportsHelper already defines ticket_printer_options.
module Admin::VenuesHelper
  # The ticket printer setting is shown only when this environment names a
  # printer, or the venue already stores a handle (which must survive a save).
  def show_venue_ticket_printer?(venue)
    TicketPrinters.all.present? || venue.ticket_printer.present?
  end

  # [label, handle] pairs for the Ticket printer select: the default printer
  # (blank), every named printer, and the venue's stored handle when this
  # environment does not define it, so saving the form keeps it.
  def venue_ticket_printer_options(venue)
    options = [[TicketPrinters::DEFAULT_LABEL, '']]
    options += TicketPrinters.all.map { |printer| [printer.label, printer.handle] }
    handle = venue.ticket_printer
    options << [unconfigured_venue_ticket_printer_label(handle), handle] if handle.present? && TicketPrinters.named(handle).nil?
    options
  end

  # The venue's printer as the show page reads it.
  def venue_ticket_printer_label(venue)
    handle = venue.ticket_printer
    return TicketPrinters::DEFAULT_LABEL if handle.blank?

    TicketPrinters.named(handle)&.label || unconfigured_venue_ticket_printer_label(handle)
  end

  def unconfigured_venue_ticket_printer_label(handle)
    "#{handle} (not configured here — prints to the default)"
  end
end
