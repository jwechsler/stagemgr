class PrintingService
  class << self
    # Unified printing method that wraps all printing operations in batches.
    # The orders are split by the printer at their show's location (see
    # TicketPrinters.for), one batch and one PrintBatchJob per printer, so no
    # batch ever mixes two printers. The job gets the printer's handle, never
    # its URL: Resque arguments are stored in Redis and the URL carries the
    # tktprint password. Order sequence is kept within each batch.
    # @param order_ids [Array<Integer>] Array of order IDs to print
    # @param batch_type [Symbol] Type of batch (:individual, :bulk, :reprint)
    # @return [Array<String>] batch_ids of the created batches, one per printer
    def print_orders(order_ids, batch_type: :individual)
      order_ids = Array(order_ids) # Ensure it's an array

      group_by_printer_handle(order_ids).map do |handle, group_ids|
        batch_id = generate_batch_id(batch_type)
        Rails.logger.info("PrintingService: Creating #{batch_type} batch #{batch_id} for #{group_ids.length} orders " \
                          "on printer #{handle || 'default'}")
        Resque.enqueue(PrintBatchJob, batch_id, group_ids, handle)
        batch_id
      end
    end

    # Print a single order (used for reprints and automatic printing)
    # @param order_id [Integer] ID of order to print
    # @param batch_type [Symbol] Type of batch (:individual, :reprint)
    # @return [String] batch_id of created batch
    def print_order(order_id, batch_type: :individual)
      # One order always makes exactly one batch.
      print_orders([order_id], batch_type: batch_type).first
    end

    # Reprint a single order
    # @param order_id [Integer] ID of order to reprint
    # @return [String] batch_id of created batch
    def reprint_order(order_id)
      print_order(order_id, batch_type: :reprint)
    end

    private

    # { handle => [order_id, ...] } in first-seen order, from one query. The
    # handle is the location's raw ticket_printer (nil when unassigned or when
    # any link from order to location is missing), not the resolved printer.
    # An id that matches no TicketOrder lands in the nil group, where the job
    # logs it as failed.
    def group_by_printer_handle(order_ids)
      return {} if order_ids.empty?

      handles = TicketOrder.where(id: order_ids)
                           .left_joins(performance: { production: { venue: :location } })
                           .pluck('orders.id', 'locations.ticket_printer')
                           .to_h
      order_ids.group_by { |order_id| handles[order_id.to_i] }
    end

    # Generate unique batch ID with type prefix
    # @param batch_type [Symbol] Type of batch
    # @return [String] Generated batch ID
    def generate_batch_id(batch_type)
      timestamp = Time.current.strftime('%Y%m%d_%H%M%S')
      random_suffix = SecureRandom.hex(4)
      prefix = batch_type.to_s.upcase

      "#{prefix}_#{timestamp}_#{random_suffix}"
    end
  end
end
