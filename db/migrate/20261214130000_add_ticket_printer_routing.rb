class AddTicketPrinterRouting < ActiveRecord::Migration[7.2]
  # Ticket printers per location. locations.ticket_printer is the handle of a
  # printer named in config/ticket_print.yml (each environment resolves it to
  # its own service); nil prints on the default printer.
  # orders.print_service is the handle of the printer whose tktprint issued
  # print_order_id, so that id is never replayed against another service. A nil
  # beside a print_order_id means the default printer (every order printed
  # before this column existed). No backfill.
  def change
    add_column :locations, :ticket_printer, :string
    add_column :orders, :print_service, :string
  end
end
