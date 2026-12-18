class PrintBatchJob
  @queue = :batch_printing

  # printer_handle names the printer of the orders' venue (see
  # PrintingService.print_orders); nil is the default printer. It defaults so
  # that jobs queued with two arguments before the handle existed still run.
  def self.perform(batch_id, order_ids, printer_handle = nil)
    printer = TicketPrinters.find(printer_handle)
    Rails.logger.info("Starting print batch job: #{batch_id} with #{order_ids.length} orders → #{printer.label}")

    successful_order_ids = []
    failed_order_ids = []

    # Orders with nothing physical to print (e.g. streaming-only) are fulfilled
    # before tktprint is contacted, so they still complete when the printer
    # service is down or not configured at all (a streaming-only venue). A
    # venue set to the CSV list never prints, so all of its orders go this way:
    # that is what lets Fulfill on an order page work at a checklist venue.
    printable_orders = fulfill_orders_without_printable_tickets(order_ids, successful_order_ids, failed_order_ids,
                                                                printing: !printer.csv_list?)
    if printable_orders.empty?
      Rails.logger.info("Completed print batch job: #{batch_id} - no printable orders; #{successful_order_ids.length} fulfilled without printing, #{failed_order_ids.length} failed")
      return
    end

    print_batch(batch_id, printable_orders, printer, successful_order_ids, failed_order_ids)
  end

  # Sends printable_orders to printer as one tktprint batch. The outcome is
  # kept per printer for the Reports page banner (TicketPrintFailures): any
  # order that failed to print, or the whole batch raising, records a failure;
  # a batch that printed everything clears it.
  def self.print_batch(batch_id, printable_orders, printer, successful_order_ids, failed_order_ids)
    client = TicketPrintClient.new(printer)
    create_print_batch(batch_id, client)

    # Send each printable order to tktprint with batch information
    failed_print_ids = []
    printable_orders.each_with_index do |(order_id, order), index|
      outcome = print_one_order(order_id, order, batch_id, index + 1, printer)
      (outcome ? successful_order_ids : failed_print_ids) << order_id
    end
    failed_order_ids.concat(failed_print_ids)

    # Close the print batch to trigger printing
    close_print_batch(batch_id, client)

    failed_print_ids.empty? ? TicketPrintFailures.clear(printer) : TicketPrintFailures.record(printer)
    Rails.logger.info("Completed print batch job: #{batch_id} - #{successful_order_ids.length} successful, #{failed_order_ids.length} failed")
  rescue StandardError => e
    TicketPrintFailures.record(printer)
    Rails.logger.error("Error in print batch job #{batch_id}: #{e.message}")
    Rails.logger.error("Backtrace: #{e.backtrace.join("\n")}")
    raise e
  end

  # Sends one order to the printer and records the result in a single save:
  # the tktprint id with the handle of the printer that issued it, and FULFILLED
  # for a PROCESSED order. Returns true on success; logs and returns false on
  # failure so the rest of the batch carries on.
  def self.print_one_order(order_id, order, batch_id, sequence, printer)
    Rails.logger.info("Processing order #{order_id} (sequence #{sequence}) for batch #{batch_id}")

    # Send to printer API with batch information (batch_id and sequence are required)
    tktprint_order_id = order.send_to_printer_api(batch_id, sequence, printer)

    if tktprint_order_id.present?
      order.print_order_id = tktprint_order_id
      order.print_service = printer.handle
    else
      Rails.logger.warn("Order #{order_id} sent to printer but no tktprint ID returned")
    end

    # Mark PROCESSED orders as FULFILLED after successful print
    if order.status == Order::PROCESSED
      order.status = Order::FULFILLED
      order.stamp_fulfillment(DigitalTicketable::FULFILLED_VIA_PAPER)
    end

    order.save!
    Rails.logger.info("Successfully sent order #{order_id} to printer (tktprint ID: #{tktprint_order_id})")
    true
  rescue StandardError => e
    Rails.logger.error("Error processing order #{order_id} in batch #{batch_id}: #{e.message}")
    Rails.logger.error("Backtrace: #{e.backtrace.join("\n")}")
    false
  end

  # Fulfills the orders that have no printable tickets and returns the rest
  # as [order_id, order] pairs, in their original order, for printing. With
  # printing: false (a CSV list venue) every order is fulfilled and none is
  # returned. An order that cannot be loaded or saved is recorded as failed
  # and left out of the batch.
  def self.fulfill_orders_without_printable_tickets(order_ids, successful_order_ids, failed_order_ids, printing: true)
    order_ids.filter_map do |order_id|
      order = TicketOrder.find(order_id)
      next [order_id, order] if printing && order.contains_printable_tickets?

      if order.status == Order::PROCESSED
        order.status = Order::FULFILLED
        # Nothing printed and nothing scanned: the time only, no method.
        order.stamp_fulfillment(nil)
      end
      order.save!
      reason = printing ? 'has no printable tickets' : 'is at a CSV list venue'
      Rails.logger.info("Order #{order_id} #{reason}; fulfilled without printing")
      successful_order_ids << order_id
      nil
    rescue StandardError => e
      Rails.logger.error("Error processing order #{order_id}: #{e.message}")
      failed_order_ids << order_id
      nil
    end
  end

  def self.create_print_batch(batch_id, client)
    Rails.logger.info("Creating print batch: #{batch_id}")

    response = client.post('print_batches', { batch_id: batch_id })

    if response.success?
      Rails.logger.info("Successfully created print batch: #{batch_id}")
    else
      error_msg = "Failed to create print batch #{batch_id}: #{response.body}"
      Rails.logger.error(error_msg)
      raise error_msg
    end
  end

  def self.close_print_batch(batch_id, client)
    Rails.logger.info("Closing print batch: #{batch_id}")

    response = client.put("print_batches/#{batch_id}/close")

    if response.success?
      Rails.logger.info("Successfully closed print batch: #{batch_id}")
    else
      error_msg = "Failed to close print batch #{batch_id}: #{response.body}"
      Rails.logger.error(error_msg)
      raise error_msg
    end
  end
end
