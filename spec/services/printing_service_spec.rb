require 'rails_helper'

RSpec.describe PrintingService, type: :service do
  let(:order) { FactoryBot.create(:ticket_order, :for_a_single_ticket) }
  let(:orders) { FactoryBot.create_list(:ticket_order, 3, :for_a_single_ticket) }
  let(:order_ids) { orders.map(&:id) }

  before do
    allow(Rails.logger).to receive(:info)
    allow(Rails.logger).to receive(:error)
  end

  describe '.print_order' do
    it 'creates a batch with single order' do
      expect(Resque).to receive(:enqueue).with(PrintBatchJob, kind_of(String), [order.id], nil)

      batch_id = PrintingService.print_order(order.id)

      expect(batch_id).to match(/^INDIVIDUAL_\d{8}_\d{6}_[a-f0-9]{8}$/)
    end

    it 'accepts batch_type parameter' do
      expect(Resque).to receive(:enqueue).with(PrintBatchJob, kind_of(String), [order.id], nil)

      batch_id = PrintingService.print_order(order.id, batch_type: :reprint)

      expect(batch_id).to match(/^REPRINT_\d{8}_\d{6}_[a-f0-9]{8}$/)
    end

    it 'logs the batch creation' do
      allow(Resque).to receive(:enqueue)

      PrintingService.print_order(order.id)

      expect(Rails.logger).to have_received(:info).with(/PrintingService: Creating individual batch .* for 1 orders/)
    end

    it 'returns the generated batch_id' do
      allow(Resque).to receive(:enqueue)

      batch_id = PrintingService.print_order(order.id)

      expect(batch_id).to be_a(String)
      expect(batch_id).not_to be_empty
    end
  end

  describe '.print_orders' do
    it 'creates a batch with multiple orders' do
      expect(Resque).to receive(:enqueue).with(PrintBatchJob, kind_of(String), order_ids, nil)

      batch_ids = PrintingService.print_orders(order_ids)

      expect(batch_ids).to contain_exactly(a_string_matching(/^INDIVIDUAL_\d{8}_\d{6}_[a-f0-9]{8}$/))
    end

    it 'accepts batch_type parameter' do
      expect(Resque).to receive(:enqueue).with(PrintBatchJob, kind_of(String), order_ids, nil)

      batch_ids = PrintingService.print_orders(order_ids, batch_type: :bulk)

      expect(batch_ids).to contain_exactly(a_string_matching(/^BULK_\d{8}_\d{6}_[a-f0-9]{8}$/))
    end

    it 'handles single order in array' do
      expect(Resque).to receive(:enqueue).with(PrintBatchJob, kind_of(String), [order.id], nil)

      batch_ids = PrintingService.print_orders([order.id])

      expect(batch_ids).to contain_exactly(a_string_matching(/^INDIVIDUAL_\d{8}_\d{6}_[a-f0-9]{8}$/))
    end

    it 'handles integer order_id by converting to array' do
      expect(Resque).to receive(:enqueue).with(PrintBatchJob, kind_of(String), [order.id], nil)

      batch_ids = PrintingService.print_orders(order.id)

      expect(batch_ids).to contain_exactly(a_string_matching(/^INDIVIDUAL_\d{8}_\d{6}_[a-f0-9]{8}$/))
    end

    it 'logs the batch creation with correct count' do
      allow(Resque).to receive(:enqueue)

      PrintingService.print_orders(order_ids)

      expect(Rails.logger).to have_received(:info).with(/PrintingService: Creating individual batch .* for 3 orders/)
    end
  end

  describe 'routing by venue printer' do
    let(:main_stage) { FactoryBot.create(:venue, ticket_printer: 'main_box_office') }
    let(:second_stage) { FactoryBot.create(:venue, ticket_printer: 'second_counter') }
    let(:enqueued) { [] }

    before do
      Rails.configuration.x.tktprint = {
        'service' => 'http://tktprint.test:3000',
        'printers' => {
          'main_box_office' => { 'label' => 'Main Box Office' },
          'second_counter' => { 'label' => 'Second Counter', 'service' => 'https://counter:pw@second.test' }
        }
      }
      # Creating orders enqueues other jobs; record only the print batches.
      allow(Resque).to receive(:enqueue) { |job, *args| enqueued << [job, *args] if job == PrintBatchJob }
    end

    def order_at(venue)
      production = FactoryBot.create(:production, venue: venue)
      performance = FactoryBot.create(:general_admission, production: production)
      FactoryBot.create(:ticket_order, performance: performance)
    end

    def jobs_by_handle
      enqueued.to_h { |(_job, _batch_id, ids, handle)| [handle, ids] }
    end

    it 'enqueues one job per printer, each with only its own orders in their given sequence and its handle' do
      main_first = order_at(main_stage)
      second_first = order_at(second_stage)
      main_second = order_at(main_stage)
      second_second = order_at(second_stage)

      PrintingService.print_orders([main_first.id, second_first.id, main_second.id, second_second.id])

      expect(jobs_by_handle).to eq(
        'main_box_office' => [main_first.id, main_second.id],
        'second_counter' => [second_first.id, second_second.id]
      )
    end

    it 'gives each job its own batch id and returns the batch ids' do
      main = order_at(main_stage)
      second = order_at(second_stage)

      batch_ids = PrintingService.print_orders([main.id, second.id], batch_type: :bulk)

      expect(batch_ids.size).to eq(2)
      expect(batch_ids).to all(match(/^BULK_\d{8}_\d{6}_[a-f0-9]{8}$/))
      expect(batch_ids.uniq.size).to eq(2)
      expect(enqueued.map { |(_job, batch_id, *)| batch_id }).to eq(batch_ids)
    end

    it 'passes a nil handle for orders at a venue with no printer' do
      unassigned = FactoryBot.create(:venue, ticket_printer: nil)
      order = order_at(unassigned)

      PrintingService.print_orders([order.id])

      expect(enqueued).to match([[PrintBatchJob, kind_of(String), [order.id], nil]])
    end

    it 'puts orders at two venues sharing a handle in one job' do
      other_main = FactoryBot.create(:venue, ticket_printer: 'main_box_office')
      first = order_at(main_stage)
      second = order_at(other_main)

      batch_ids = PrintingService.print_orders([first.id, second.id])

      expect(batch_ids.size).to eq(1)
      expect(jobs_by_handle).to eq('main_box_office' => [first.id, second.id])
    end

    it 'splits two venues in the same location on different printers into two jobs' do
      building = FactoryBot.create(:location)
      stage = FactoryBot.create(:venue, location: building, ticket_printer: 'main_box_office')
      studio = FactoryBot.create(:venue, location: building, ticket_printer: 'second_counter')
      stage_order = order_at(stage)
      studio_order = order_at(studio)

      batch_ids = PrintingService.print_orders([stage_order.id, studio_order.id])

      expect(batch_ids.size).to eq(2)
      expect(jobs_by_handle).to eq('main_box_office' => [stage_order.id], 'second_counter' => [studio_order.id])
    end

    it 'passes the stored handle of a venue whose printer this environment does not define' do
      order = order_at(FactoryBot.create(:venue, ticket_printer: 'lobby_kiosk'))

      PrintingService.print_orders([order.id])

      expect(jobs_by_handle).to eq('lobby_kiosk' => [order.id])
    end

    it 'puts an order id that matches no order in the nil group' do
      main = order_at(main_stage)
      missing_id = TicketOrder.maximum(:id).to_i + 1000

      PrintingService.print_orders([main.id, missing_id])

      expect(jobs_by_handle).to eq('main_box_office' => [main.id], nil => [missing_id])
    end

    it 'returns one batch id String from print_order' do
      batch_id = PrintingService.print_order(order_at(second_stage).id)

      expect(batch_id).to be_a(String)
      expect(enqueued.size).to eq(1)
      expect(enqueued[0][3]).to eq('second_counter')
    end

    it 'returns one batch id String from reprint_order' do
      batch_id = PrintingService.reprint_order(order_at(second_stage).id)

      expect(batch_id).to be_a(String)
      expect(batch_id).to start_with('REPRINT_')
      expect(enqueued[0][3]).to eq('second_counter')
    end
  end

  describe '.reprint_order' do
    it 'creates a reprint batch' do
      expect(Resque).to receive(:enqueue).with(PrintBatchJob, kind_of(String), [order.id], nil)

      batch_id = PrintingService.reprint_order(order.id)

      expect(batch_id).to match(/^REPRINT_\d{8}_\d{6}_[a-f0-9]{8}$/)
    end

    it 'is equivalent to print_order with reprint batch_type' do
      expect(PrintingService).to receive(:print_order).with(order.id, batch_type: :reprint)

      PrintingService.reprint_order(order.id)
    end
  end

  describe '.generate_batch_id' do
    it 'generates unique batch IDs' do
      batch_id1 = PrintingService.send(:generate_batch_id, :individual)
      batch_id2 = PrintingService.send(:generate_batch_id, :individual)

      expect(batch_id1).not_to eq(batch_id2)
    end

    it 'includes batch type prefix' do
      batch_id = PrintingService.send(:generate_batch_id, :test)

      expect(batch_id).to start_with('TEST_')
    end

    it 'includes timestamp' do
      batch_id = PrintingService.send(:generate_batch_id, :individual)
      timestamp = Time.current.strftime('%Y%m%d_%H%M%S')

      expect(batch_id).to include(timestamp)
    end

    it 'includes random suffix' do
      batch_id = PrintingService.send(:generate_batch_id, :individual)

      expect(batch_id).to match(/^INDIVIDUAL_\d{8}_\d{6}_[a-f0-9]{8}$/)
    end

    it 'generates different suffixes for same timestamp' do
      allow(Time).to receive(:current).and_return(Time.parse('2025-01-01 12:00:00'))

      batch_id1 = PrintingService.send(:generate_batch_id, :individual)
      batch_id2 = PrintingService.send(:generate_batch_id, :individual)

      expect(batch_id1).not_to eq(batch_id2)
      expect(batch_id1).to start_with('INDIVIDUAL_20250101_120000_')
      expect(batch_id2).to start_with('INDIVIDUAL_20250101_120000_')
    end
  end

  describe 'batch type variations' do
    it 'supports individual batch type' do
      batch_id = PrintingService.send(:generate_batch_id, :individual)
      expect(batch_id).to start_with('INDIVIDUAL_')
    end

    it 'supports reprint batch type' do
      batch_id = PrintingService.send(:generate_batch_id, :reprint)
      expect(batch_id).to start_with('REPRINT_')
    end

    it 'supports bulk batch type' do
      batch_id = PrintingService.send(:generate_batch_id, :bulk)
      expect(batch_id).to start_with('BULK_')
    end

    it 'supports legacy batch type' do
      batch_id = PrintingService.send(:generate_batch_id, :legacy)
      expect(batch_id).to start_with('LEGACY_')
    end
  end

  describe 'error handling' do
    it 'handles empty order array' do
      expect(Resque).not_to receive(:enqueue)

      expect(PrintingService.print_orders([])).to eq([])
    end

    it 'handles nil order_ids' do
      expect(Resque).not_to receive(:enqueue)

      expect(PrintingService.print_orders(nil)).to eq([])
    end
  end

  describe 'integration with existing job system' do
    it 'enqueues PrintBatchJob with correct parameters' do
      expect(Resque).to receive(:enqueue).with(PrintBatchJob, kind_of(String), [order.id], nil)

      PrintingService.print_order(order.id)
    end

    it 'generates batch_id in expected format for job consumption' do
      allow(Resque).to receive(:enqueue) do |job_class, *args|
        next unless job_class == PrintBatchJob

        batch_id, order_ids = args
        expect(batch_id).to be_a(String)
        expect(batch_id).not_to be_empty
        expect(order_ids).to eq([order.id])
      end

      PrintingService.print_order(order.id)
    end
  end
end
