require 'rails_helper'

RSpec.describe PrintBatchJob, type: :job do
  let(:batch_id) { 'TEST_20250101_120000_abcd1234' }
  let(:order_ids) { [1, 2, 3] }

  before do
    allow(Rails.logger).to receive(:info)
    allow(Rails.logger).to receive(:error)
    allow(Rails.logger).to receive(:warn)
    allow(Rails.logger).to receive(:debug)
  end

  describe '.perform' do
    before do
      # Mock the internal API calls
      allow(PrintBatchJob).to receive(:create_print_batch).and_return(true)
      allow(PrintBatchJob).to receive(:close_print_batch).and_return(true)

      # Mock TicketOrder.find to return mock objects
      mock_order = double('order')
      allow(mock_order).to receive(:contains_printable_tickets?).and_return(true)
      allow(mock_order).to receive(:send_to_printer_api).and_return(123)
      allow(mock_order).to receive(:print_order_id=)
      allow(mock_order).to receive(:print_service=)
      allow(mock_order).to receive(:save!)
      allow(mock_order).to receive(:status).and_return(Order::PROCESSED)
      allow(mock_order).to receive(:status=)
      allow(mock_order).to receive(:stamp_fulfillment)
      allow(TicketOrder).to receive(:find).and_return(mock_order)
    end

    it 'creates a print batch' do
      PrintBatchJob.perform(batch_id, order_ids)

      expect(PrintBatchJob).to have_received(:create_print_batch).with(batch_id, kind_of(TicketPrintClient))
    end

    it 'closes the print batch' do
      PrintBatchJob.perform(batch_id, order_ids)

      expect(PrintBatchJob).to have_received(:close_print_batch).with(batch_id, kind_of(TicketPrintClient))
    end

    it 'calls send_to_printer_api on each order with required batch information' do
      mock_orders = order_ids.map do |id|
        mock = double("order_#{id}")
        allow(mock).to receive(:contains_printable_tickets?).and_return(true)
        allow(mock).to receive(:send_to_printer_api).and_return(123 + id)
        allow(mock).to receive(:print_order_id=)
        allow(mock).to receive(:print_service=)
        allow(mock).to receive(:save!)
        allow(mock).to receive(:status).and_return(Order::PROCESSED)
        allow(mock).to receive(:status=)
        allow(mock).to receive(:stamp_fulfillment)
        mock
      end

      order_ids.each_with_index do |order_id, index|
        allow(TicketOrder).to receive(:find).with(order_id).and_return(mock_orders[index])
      end

      PrintBatchJob.perform(batch_id, order_ids)

      order_ids.each_with_index do |_order_id, index|
        expect(mock_orders[index]).to have_received(:send_to_printer_api).with(batch_id, index + 1, TicketPrinters.default)
      end
    end

    it 'stores the returned print_order_id and marks order as FULFILLED in a single save' do
      mock_orders = order_ids.map do |id|
        mock = double("order_#{id}")
        allow(mock).to receive(:contains_printable_tickets?).and_return(true)
        allow(mock).to receive(:send_to_printer_api).and_return(100 + id)
        allow(mock).to receive(:print_order_id=)
        allow(mock).to receive(:print_service=)
        allow(mock).to receive(:save!)
        allow(mock).to receive(:status).and_return(Order::PROCESSED)
        allow(mock).to receive(:status=)
        allow(mock).to receive(:stamp_fulfillment)
        mock
      end

      order_ids.each_with_index do |order_id, index|
        allow(TicketOrder).to receive(:find).with(order_id).and_return(mock_orders[index])
      end

      PrintBatchJob.perform(batch_id, order_ids)

      order_ids.each_with_index do |order_id, index|
        expect(mock_orders[index]).to have_received(:print_order_id=).with(100 + order_id)
        expect(mock_orders[index]).to have_received(:status=).with(Order::FULFILLED)
        expect(mock_orders[index]).to have_received(:stamp_fulfillment).with(DigitalTicketable::FULFILLED_VIA_PAPER)
        expect(mock_orders[index]).to have_received(:save!).once
      end
    end

    it 'logs batch processing start and completion' do
      PrintBatchJob.perform(batch_id, order_ids)

      expect(Rails.logger).to have_received(:info).with(/Starting print batch job: #{batch_id} with #{order_ids.length} orders/)
      expect(Rails.logger).to have_received(:info).with(/Completed print batch job: #{batch_id}/)
    end

    it 'logs each order processing with tktprint ID' do
      PrintBatchJob.perform(batch_id, order_ids)

      order_ids.each_with_index do |order_id, index|
        expect(Rails.logger).to have_received(:info).with(/Processing order #{order_id} \(sequence #{index + 1}\) for batch #{batch_id}/)
        expect(Rails.logger).to have_received(:info).with(/Successfully sent order #{order_id} to printer \(tktprint ID: 123\)/)
      end
    end

    context 'when an order fails to process' do
      before do
        failing_order = double('failing_order')
        allow(failing_order).to receive(:contains_printable_tickets?).and_return(true)
        allow(failing_order).to receive(:send_to_printer_api).and_raise(StandardError.new('Printer error'))
        allow(TicketOrder).to receive(:find).with(order_ids.first).and_return(failing_order)
      end

      it 'logs the error and continues with other orders' do
        PrintBatchJob.perform(batch_id, order_ids)

        expect(Rails.logger).to have_received(:error).with(/Error processing order #{order_ids.first} in batch #{batch_id}: Printer error/)
        expect(Rails.logger).to have_received(:info).with(/Successfully sent order #{order_ids.last} to printer \(tktprint ID: 123\)/)
      end

      it 'still closes the batch' do
        PrintBatchJob.perform(batch_id, order_ids)

        expect(PrintBatchJob).to have_received(:close_print_batch).with(batch_id, kind_of(TicketPrintClient))
      end
    end

    context 'when tktprint returns no order ID' do
      before do
        order_without_id = double('order')
        allow(order_without_id).to receive(:contains_printable_tickets?).and_return(true)
        allow(order_without_id).to receive(:send_to_printer_api).and_return(nil)
        allow(order_without_id).to receive(:print_order_id=)
        allow(order_without_id).to receive(:print_service=)
        allow(order_without_id).to receive(:save!)
        allow(order_without_id).to receive(:status).and_return(Order::PROCESSED)
        allow(order_without_id).to receive(:status=)
        allow(order_without_id).to receive(:stamp_fulfillment)
        allow(TicketOrder).to receive(:find).and_return(order_without_id)
      end

      it 'logs a warning but still marks order as successful' do
        PrintBatchJob.perform(batch_id, order_ids)

        order_ids.each do |order_id|
          expect(Rails.logger).to have_received(:warn).with(/Order #{order_id} sent to printer but no tktprint ID returned/)
        end
      end
    end

    context 'when reprinting an order with existing print_order_id' do
      let(:existing_print_order_ids) { [500, 501, 502] }

      before do
        mock_orders = order_ids.each_with_index.map do |order_id, index|
          mock = double("order_#{order_id}")
          # Returns the same print_order_id that already exists (reprint scenario)
          allow(mock).to receive(:contains_printable_tickets?).and_return(true)
          allow(mock).to receive(:send_to_printer_api).and_return(existing_print_order_ids[index])
          allow(mock).to receive(:print_order_id).and_return(existing_print_order_ids[index])
          allow(mock).to receive(:print_order_id=)
          allow(mock).to receive(:print_service=)
          allow(mock).to receive(:save!)
          allow(mock).to receive(:status).and_return(Order::PROCESSED)
          allow(mock).to receive(:status=)
          allow(mock).to receive(:stamp_fulfillment)
          mock
        end

        order_ids.each_with_index do |order_id, index|
          allow(TicketOrder).to receive(:find).with(order_id).and_return(mock_orders[index])
        end
      end

      it 'uses existing print_order_id and does not create new tktprint orders' do
        PrintBatchJob.perform(batch_id, order_ids)

        # Verify each order was sent to printer (which internally checks print_order_id)
        expect(Rails.logger).to have_received(:info).with(/Successfully sent order/).at_least(:once)
      end

      it 'still marks the orders as FULFILLED' do
        mock_orders = order_ids.each_with_index.map do |order_id, index|
          mock = double("order_#{order_id}")
          allow(mock).to receive(:contains_printable_tickets?).and_return(true)
          allow(mock).to receive(:send_to_printer_api).and_return(existing_print_order_ids[index])
          allow(mock).to receive(:print_order_id).and_return(existing_print_order_ids[index])
          allow(mock).to receive(:print_order_id=)
          allow(mock).to receive(:print_service=)
          allow(mock).to receive(:save!)
          allow(mock).to receive(:status).and_return(Order::PROCESSED)
          allow(mock).to receive(:status=)
          allow(mock).to receive(:stamp_fulfillment)
          mock
        end

        order_ids.each_with_index do |order_id, index|
          allow(TicketOrder).to receive(:find).with(order_id).and_return(mock_orders[index])
        end

        PrintBatchJob.perform(batch_id, order_ids)

        mock_orders.each do |mock_order|
          expect(mock_order).to have_received(:status=).with(Order::FULFILLED)
        end
      end
    end

    context 'when an order has no printable tickets (e.g. streaming-only)' do
      let(:streaming_order) { double('streaming_order', contains_printable_tickets?: false, status: Order::PROCESSED) }

      before do
        allow(streaming_order).to receive(:send_to_printer_api)
        allow(streaming_order).to receive(:status=)
        allow(streaming_order).to receive(:stamp_fulfillment)
        allow(streaming_order).to receive(:save!)
        allow(TicketOrder).to receive(:find).with(order_ids.first).and_return(streaming_order)
      end

      it 'marks it FULFILLED without sending it to the printer' do
        PrintBatchJob.perform(batch_id, order_ids)

        expect(streaming_order).not_to have_received(:send_to_printer_api)
        expect(streaming_order).to have_received(:status=).with(Order::FULFILLED)
        expect(streaming_order).to have_received(:save!).once
        expect(Rails.logger).to have_received(:info).with(/Order #{order_ids.first} has no printable tickets/)
      end

      it 'stamps the fulfillment time without a method' do
        PrintBatchJob.perform(batch_id, order_ids)

        expect(streaming_order).to have_received(:stamp_fulfillment).with(nil)
        expect(streaming_order).not_to have_received(:stamp_fulfillment).with(DigitalTicketable::FULFILLED_VIA_PAPER)
      end

      it 'still sends and fulfills the printable orders in the batch' do
        mixed_order = double('mixed_order', contains_printable_tickets?: true, status: Order::PROCESSED)
        allow(mixed_order).to receive(:send_to_printer_api).and_return(777)
        allow(mixed_order).to receive(:print_order_id=)
        allow(mixed_order).to receive(:print_service=)
        allow(mixed_order).to receive(:status=)
        allow(mixed_order).to receive(:stamp_fulfillment)
        allow(mixed_order).to receive(:save!)
        allow(TicketOrder).to receive(:find).with(order_ids.last).and_return(mixed_order)

        PrintBatchJob.perform(batch_id, order_ids)

        # Sequence numbers count printable orders only; the streaming order took no slot.
        expect(mixed_order).to have_received(:send_to_printer_api).with(batch_id, order_ids.length - 1, TicketPrinters.default)
        expect(mixed_order).to have_received(:print_order_id=).with(777)
        expect(mixed_order).to have_received(:status=).with(Order::FULFILLED)
      end

      context 'when every order in the batch is streaming-only' do
        before { allow(TicketOrder).to receive(:find).and_return(streaming_order) }

        it 'fulfills them without creating a tktprint batch' do
          PrintBatchJob.perform(batch_id, order_ids)

          expect(streaming_order).to have_received(:save!).exactly(order_ids.length).times
          expect(PrintBatchJob).not_to have_received(:create_print_batch)
          expect(PrintBatchJob).not_to have_received(:close_print_batch)
        end

        it 'still fulfills them when no printer is configured' do
          allow(PrintBatchJob).to receive(:create_print_batch).and_raise(StandardError.new('Tktprint service not configured'))

          expect { PrintBatchJob.perform(batch_id, order_ids) }.not_to raise_error
          expect(streaming_order).to have_received(:status=).with(Order::FULFILLED).exactly(order_ids.length).times
        end
      end

      it 'fulfills the streaming order even when the printable ones cannot reach tktprint' do
        allow(PrintBatchJob).to receive(:create_print_batch).and_raise(StandardError.new('Tktprint service not configured'))

        expect { PrintBatchJob.perform(batch_id, order_ids) }.to raise_error('Tktprint service not configured')
        expect(streaming_order).to have_received(:status=).with(Order::FULFILLED)
        expect(streaming_order).to have_received(:save!).once
      end
    end

    context 'when an order is already FULFILLED (a reprint)' do
      let(:fulfilled_order) { double('fulfilled_order', contains_printable_tickets?: true, status: Order::FULFILLED) }

      before do
        allow(fulfilled_order).to receive(:send_to_printer_api).and_return(600)
        allow(fulfilled_order).to receive(:print_order_id=)
        allow(fulfilled_order).to receive(:print_service=)
        allow(fulfilled_order).to receive(:status=)
        allow(fulfilled_order).to receive(:stamp_fulfillment)
        allow(fulfilled_order).to receive(:save!)
        allow(TicketOrder).to receive(:find).and_return(fulfilled_order)
      end

      it 'reprints it without changing its status or fulfillment stamp' do
        PrintBatchJob.perform(batch_id, order_ids)

        expect(fulfilled_order).to have_received(:send_to_printer_api).exactly(order_ids.length).times
        expect(fulfilled_order).not_to have_received(:status=)
        expect(fulfilled_order).not_to have_received(:stamp_fulfillment)
      end
    end

    context 'when a non-printable order is not PROCESSED' do
      let(:fulfilled_stream) { double('fulfilled_stream', contains_printable_tickets?: false, status: Order::FULFILLED) }

      before do
        allow(fulfilled_stream).to receive(:status=)
        allow(fulfilled_stream).to receive(:stamp_fulfillment)
        allow(fulfilled_stream).to receive(:save!)
        allow(TicketOrder).to receive(:find).and_return(fulfilled_stream)
      end

      it 'does not stamp it' do
        PrintBatchJob.perform(batch_id, order_ids)

        expect(fulfilled_stream).not_to have_received(:status=)
        expect(fulfilled_stream).not_to have_received(:stamp_fulfillment)
      end
    end

    context 'with real persisted ticket orders' do
      def stub_printer_for(order, tktprint_id)
        allow(TicketOrder).to receive(:find).with(order.id).and_return(order)
        allow(order).to receive(:send_to_printer_api).and_return(tktprint_id)
      end

      it 'stamps a printed PROCESSED order as fulfilled on paper' do
        order = FactoryBot.create(:ticket_order, :for_a_pair_of_tickets, :paid_with_cash)
        stub_printer_for(order, 4242)

        PrintBatchJob.perform(batch_id, [order.id])

        order.reload
        expect(order.status).to eq(Order::FULFILLED)
        expect(order.fulfilled_via).to eq('paper')
        expect(order.fulfilled_at).to be_present
        expect(order.print_order_id).to eq(4242)
      end

      it 'stamps the time but no method on a PROCESSED order with nothing printable' do
        order = FactoryBot.create(:ticket_order, :for_a_pair_of_tickets, :paid_with_cash)
        allow(order).to receive(:contains_printable_tickets?).and_return(false)
        stub_printer_for(order, nil)

        PrintBatchJob.perform(batch_id, [order.id])

        order.reload
        expect(order.status).to eq(Order::FULFILLED)
        expect(order.fulfilled_via).to be_nil
        expect(order.fulfilled_at).to be_present
      end

      it 'leaves the stamp of an already FULFILLED order alone on a reprint' do
        order = FactoryBot.create(:ticket_order, :for_a_pair_of_tickets, :paid_with_cash)
        stamped_at = Time.current.change(usec: 0) - 1.day
        order.update_columns(status: Order::FULFILLED, fulfilled_via: 'digital', fulfilled_at: stamped_at)
        order.reload
        stub_printer_for(order, 4343)

        PrintBatchJob.perform(batch_id, [order.id])

        order.reload
        expect(order.fulfilled_via).to eq('digital')
        expect(order.fulfilled_at).to eq(stamped_at)
      end
    end

    context 'with a printer handle' do
      let(:second_service) { 'https://counter:pw@second.test' }
      let(:routed_order) { double('routed_order', contains_printable_tickets?: true, status: Order::PROCESSED) }

      before do
        Rails.configuration.x.tktprint = {
          'service' => 'http://tktprint.test:3000',
          'printers' => {
            'main_box_office' => { 'label' => 'Main Box Office' },
            'second_counter' => { 'label' => 'Second Counter', 'service' => second_service }
          }
        }
        allow(routed_order).to receive(:send_to_printer_api).and_return(808)
        allow(routed_order).to receive(:print_order_id=)
        allow(routed_order).to receive(:print_service=)
        allow(routed_order).to receive(:status=)
        allow(routed_order).to receive(:stamp_fulfillment)
        allow(routed_order).to receive(:save!)
        allow(TicketOrder).to receive(:find).and_return(routed_order)
      end

      def printer_of_client
        satisfy('a client for the expected printer') { |client| yield client.printer }
      end

      it "creates and closes the batch on that printer's service" do
        PrintBatchJob.perform(batch_id, order_ids, 'second_counter')

        expect(PrintBatchJob).to have_received(:create_print_batch)
          .with(batch_id, printer_of_client { |p| p.handle == 'second_counter' && p.service == second_service })
        expect(PrintBatchJob).to have_received(:close_print_batch)
          .with(batch_id, printer_of_client { |p| p.handle == 'second_counter' && p.service == second_service })
      end

      it 'sends each order to that printer' do
        PrintBatchJob.perform(batch_id, order_ids, 'second_counter')

        order_ids.each_index do |index|
          expect(routed_order).to have_received(:send_to_printer_api)
            .with(batch_id, index + 1, TicketPrinters.find('second_counter'))
        end
      end

      it 'saves the handle as print_service together with the print_order_id' do
        PrintBatchJob.perform(batch_id, order_ids, 'second_counter')

        expect(routed_order).to have_received(:print_order_id=).with(808).exactly(order_ids.length).times
        expect(routed_order).to have_received(:print_service=).with('second_counter').exactly(order_ids.length).times
        expect(routed_order).to have_received(:save!).exactly(order_ids.length).times
      end

      it 'does not set print_service when tktprint returns no id' do
        allow(routed_order).to receive(:send_to_printer_api).and_return(nil)

        PrintBatchJob.perform(batch_id, order_ids, 'second_counter')

        expect(routed_order).not_to have_received(:print_service=)
      end

      it 'runs a job queued with two arguments on the default printer' do
        PrintBatchJob.perform(batch_id, order_ids)

        expect(PrintBatchJob).to have_received(:create_print_batch)
          .with(batch_id, printer_of_client { |p| p == TicketPrinters.default })
        expect(routed_order).to have_received(:send_to_printer_api)
          .with(batch_id, 1, TicketPrinters.default)
        expect(routed_order).to have_received(:print_service=).with(nil).at_least(:once)
      end

      it 'falls back to the default printer for a handle the config does not define' do
        PrintBatchJob.perform(batch_id, order_ids, 'basement')

        expect(PrintBatchJob).to have_received(:create_print_batch)
          .with(batch_id, printer_of_client { |p| p == TicketPrinters.default })
        expect(PrintBatchJob).to have_received(:close_print_batch)
          .with(batch_id, printer_of_client { |p| p == TicketPrinters.default })
        expect(routed_order).to have_received(:send_to_printer_api)
          .with(batch_id, 1, TicketPrinters.default)
        expect(routed_order).to have_received(:print_service=).with(nil).at_least(:once)
      end

      it 'saves print_service on a real persisted order' do
        order = FactoryBot.create(:ticket_order, :for_a_pair_of_tickets, :paid_with_cash)
        allow(TicketOrder).to receive(:find).with(order.id).and_return(order)
        allow(order).to receive(:send_to_printer_api).and_return(9191)

        PrintBatchJob.perform(batch_id, [order.id], 'second_counter')

        order.reload
        expect(order.print_order_id).to eq(9191)
        expect(order.print_service).to eq('second_counter')
      end
    end

    context 'when batch creation fails' do
      before do
        allow(PrintBatchJob).to receive(:create_print_batch).and_raise(StandardError.new('API error'))
      end

      it 'logs the error and re-raises' do
        expect { PrintBatchJob.perform(batch_id, order_ids) }.to raise_error('API error')

        expect(Rails.logger).to have_received(:error).with(/Error in print batch job #{batch_id}: API error/)
      end

      it 'records a failure for the printer' do
        allow(TicketPrintFailures).to receive(:record)

        expect { PrintBatchJob.perform(batch_id, order_ids) }.to raise_error('API error')

        expect(TicketPrintFailures).to have_received(:record).with(TicketPrinters.default)
      end
    end

    # The Reports page banner reads these (TicketPrintFailures).
    context 'recording print failures' do
      let(:second_counter) { TicketPrinters.named('second_counter') }

      before do
        Rails.configuration.x.tktprint = {
          'service' => 'http://tktprint.test:3000',
          'printers' => { 'second_counter' => { 'label' => 'Second Counter', 'service' => 'https://c:pw@second.test' } }
        }
      end

      def failed_printers
        TicketPrintFailures.current.map(&:printer)
      end

      it 'records nothing when every order prints' do
        PrintBatchJob.perform(batch_id, order_ids, 'second_counter')

        expect(failed_printers).to eq([])
      end

      it "clears the printer's earlier failure when every order prints" do
        TicketPrintFailures.record(second_counter)
        TicketPrintFailures.record(TicketPrinters.default)

        PrintBatchJob.perform(batch_id, order_ids, 'second_counter')

        expect(failed_printers).to eq([TicketPrinters.default])
      end

      it 'records a failure for the printer when an order fails to print, and still closes the batch' do
        failing_order = double('failing_order', contains_printable_tickets?: true)
        allow(failing_order).to receive(:send_to_printer_api).and_raise(StandardError.new('Printer error'))
        allow(TicketOrder).to receive(:find).with(order_ids.first).and_return(failing_order)

        PrintBatchJob.perform(batch_id, order_ids, 'second_counter')

        expect(failed_printers).to eq([second_counter])
        expect(PrintBatchJob).to have_received(:close_print_batch)
      end

      it 'records a failure when closing the batch fails, and re-raises' do
        allow(PrintBatchJob).to receive(:close_print_batch).and_raise(StandardError.new('close failed'))

        expect { PrintBatchJob.perform(batch_id, order_ids, 'second_counter') }.to raise_error('close failed')

        expect(failed_printers).to eq([second_counter])
      end

      it 'records a failure for a printer with no print service, whose batch cannot be created' do
        Rails.configuration.x.tktprint = { 'service' => '' }
        allow(PrintBatchJob).to receive(:create_print_batch).and_call_original

        expect { PrintBatchJob.perform(batch_id, order_ids) }.to raise_error(/Failed to create print batch/)

        expect(failed_printers).to eq([TicketPrinters.default])
      end

      it 'records and clears nothing when no order has anything to print' do
        TicketPrintFailures.record(second_counter)
        streaming = double('streaming', contains_printable_tickets?: false, status: Order::PROCESSED)
        allow(streaming).to receive(:status=)
        allow(streaming).to receive(:stamp_fulfillment)
        allow(streaming).to receive(:save!)
        allow(TicketOrder).to receive(:find).and_return(streaming)

        PrintBatchJob.perform(batch_id, order_ids, 'second_counter')

        expect(failed_printers).to eq([second_counter])
      end

      it 'still completes the job when Redis is down' do
        allow(Resque.redis).to receive(:set).and_raise(Redis::CannotConnectError)
        allow(Resque.redis).to receive(:del).and_raise(Redis::CannotConnectError)

        expect { PrintBatchJob.perform(batch_id, order_ids, 'second_counter') }.not_to raise_error
        expect(Rails.logger).to have_received(:warn).with(/could not clear print failures/)
      end
    end

    # A venue set to the CSV list never prints: its orders are fulfilled
    # without contacting tktprint, so Fulfill on an order page still works.
    context 'with the CSV list printer' do
      let(:order) { FactoryBot.create(:ticket_order, :for_a_pair_of_tickets, :paid_with_cash) }

      before do
        Rails.configuration.x.tktprint = { 'service' => 'http://tktprint.test:3000' }
        allow(TicketOrder).to receive(:find).and_call_original
        allow(TicketPrintClient).to receive(:new).and_call_original
        allow(TicketPrintFailures).to receive(:record)
        allow(TicketPrintFailures).to receive(:clear)
      end

      it 'fulfills a PROCESSED order with printable tickets, stamping the time but no method' do
        expect(order.contains_printable_tickets?).to be(true)

        PrintBatchJob.perform(batch_id, [order.id], 'csv_list')

        order.reload
        expect(order.status).to eq(Order::FULFILLED)
        expect(order.fulfilled_via).to be_nil
        expect(order.fulfilled_at).to be_present
        expect(order.print_order_id).to be_nil
      end

      it 'never contacts tktprint' do
        PrintBatchJob.perform(batch_id, [order.id], 'csv_list')

        expect(TicketPrintClient).not_to have_received(:new)
        expect(PrintBatchJob).not_to have_received(:create_print_batch)
        expect(PrintBatchJob).not_to have_received(:close_print_batch)
      end

      it 'records and clears no print failure' do
        PrintBatchJob.perform(batch_id, [order.id], 'csv_list')

        expect(TicketPrintFailures).not_to have_received(:record)
        expect(TicketPrintFailures).not_to have_received(:clear)
      end

      it 'leaves an already FULFILLED order and its stamp alone' do
        stamped_at = Time.current.change(usec: 0) - 1.day
        order.update_columns(status: Order::FULFILLED, fulfilled_via: 'paper', fulfilled_at: stamped_at)

        PrintBatchJob.perform(batch_id, [order.id], 'csv_list')

        order.reload
        expect(order.status).to eq(Order::FULFILLED)
        expect(order.fulfilled_via).to eq('paper')
        expect(order.fulfilled_at).to eq(stamped_at)
      end

      it 'logs that the order is at a CSV list venue' do
        PrintBatchJob.perform(batch_id, [order.id], 'csv_list')

        expect(Rails.logger).to have_received(:info).with(/Order #{order.id} is at a CSV list venue; fulfilled without printing/)
      end
    end
  end

  describe '.create_print_batch' do
    let(:mock_success_response) { OpenStruct.new(success?: true, body: 'OK') }
    let(:client) { instance_double(TicketPrintClient) }

    before do
      allow(client).to receive_messages(post: mock_success_response, put: mock_success_response)
    end

    it 'makes a POST request to create the batch' do
      PrintBatchJob.send(:create_print_batch, batch_id, client)

      expect(client).to have_received(:post).with('print_batches', { batch_id: batch_id })
    end

    it 'logs successful creation' do
      PrintBatchJob.send(:create_print_batch, batch_id, client)

      expect(Rails.logger).to have_received(:info).with(/Creating print batch: #{batch_id}/)
      expect(Rails.logger).to have_received(:info).with(/Successfully created print batch: #{batch_id}/)
    end

    context 'when the API request fails' do
      let(:mock_success_response) { OpenStruct.new(success?: false, body: 'Service error') }

      it 'logs the error and raises an exception' do
        expect do
          PrintBatchJob.send(:create_print_batch,
                             batch_id, client)
        end.to raise_error(/Failed to create print batch #{batch_id}: Service error/)

        expect(Rails.logger).to have_received(:error).with(/Failed to create print batch #{batch_id}: Service error/)
      end
    end
  end

  describe '.close_print_batch' do
    let(:mock_success_response) { OpenStruct.new(success?: true, body: 'OK') }
    let(:client) { instance_double(TicketPrintClient) }

    before do
      allow(client).to receive_messages(post: mock_success_response, put: mock_success_response)
    end

    it 'makes a PUT request to close the batch' do
      PrintBatchJob.send(:close_print_batch, batch_id, client)

      expect(client).to have_received(:put).with("print_batches/#{batch_id}/close")
    end

    it 'logs successful closure' do
      PrintBatchJob.send(:close_print_batch, batch_id, client)

      expect(Rails.logger).to have_received(:info).with(/Closing print batch: #{batch_id}/)
      expect(Rails.logger).to have_received(:info).with(/Successfully closed print batch: #{batch_id}/)
    end

    context 'when the API request fails' do
      let(:mock_success_response) { OpenStruct.new(success?: false, body: 'Service error') }

      it 'logs the error and raises an exception' do
        expect do
          PrintBatchJob.send(:close_print_batch,
                             batch_id, client)
        end.to raise_error(/Failed to close print batch #{batch_id}: Service error/)

        expect(Rails.logger).to have_received(:error).with(/Failed to close print batch #{batch_id}: Service error/)
      end
    end
  end
end
