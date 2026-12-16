class AddTicketPrinterRouting < ActiveRecord::Migration[7.2]
  # Ticket printers per venue. venues.ticket_printer is the handle of a printer
  # named in config/ticket_print.yml (each environment resolves it to its own
  # service); nil prints on the default printer. Per venue, not per location:
  # one building can hold more than one box office, each with its own printer.
  # orders.print_service is the handle of the printer whose tktprint issued
  # print_order_id, so that id is never replayed against another service. A nil
  # beside a print_order_id means the default printer (every order printed
  # before this column existed). No backfill.
  def change
    add_column :venues, :ticket_printer, :string
    add_column :orders, :print_service, :string
  end
end
