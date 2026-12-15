# View helpers for the admin Locations pages.
module Admin::LocationsHelper
  # The ticket printer setting is shown only when this environment names a
  # printer, or the location already stores a handle (which must survive a save).
  def show_ticket_printer_setting?(location)
    TicketPrinters.all.present? || location.ticket_printer.present?
  end

  # [label, handle] pairs for the Ticket printer select: the default printer
  # (blank), every named printer, and the location's stored handle when this
  # environment does not define it, so saving the form keeps it.
  def ticket_printer_options(location)
    options = [[TicketPrinters::DEFAULT_LABEL, '']]
    options += TicketPrinters.all.map { |printer| [printer.label, printer.handle] }
    handle = location.ticket_printer
    options << [unconfigured_ticket_printer_label(handle), handle] if handle.present? && TicketPrinters.named(handle).nil?
    options
  end

  # The location's printer as the show page reads it.
  def ticket_printer_label(location)
    handle = location.ticket_printer
    return TicketPrinters::DEFAULT_LABEL if handle.blank?

    TicketPrinters.named(handle)&.label || unconfigured_ticket_printer_label(handle)
  end

  def unconfigured_ticket_printer_label(handle)
    "#{handle} (not configured here — prints to the default)"
  end
end
