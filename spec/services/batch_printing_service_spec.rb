require 'rails_helper'

RSpec.describe BatchPrintingService, type: :service do
  describe '.create_and_process_batch' do
    let(:performance) { FactoryBot.create(:performance) }
    let(:orders) { FactoryBot.create_list(:ticket_order, 3, :for_a_single_ticket, performance: performance) }

    before do
      allow(Resque).to receive(:enqueue)
    end

    context 'with valid orders' do
      it 'creates a batch with generated ID' do
        batch_ids = BatchPrintingService.create_and_process_batch(orders)

        expect(batch_ids).to contain_exactly(a_string_matching(/\d{8}_\d{6}_[a-f0-9]{8}/))
      end

      it 'enqueues a PrintBatchJob with batch_id and order_ids' do
        batch_ids = BatchPrintingService.create_and_process_batch(orders)

        expect(Resque).to have_received(:enqueue).with(
          PrintBatchJob,
          batch_ids.first,
          orders.map(&:id),
          nil
        )
      end

      it 'logs the batch creation' do
        allow(Rails.logger).to receive(:info)
        expect(Rails.logger).to receive(:info).with(/Creating bulk batch with orders:/)

        BatchPrintingService.create_and_process_batch(orders)
      end
    end

    context 'with empty orders' do
      it 'returns false' do
        result = BatchPrintingService.create_and_process_batch([])

        expect(result).to be false
      end

      it 'does not enqueue any jobs' do
        BatchPrintingService.create_and_process_batch([])

        expect(Resque).not_to have_received(:enqueue)
      end
    end
  end

  describe '.check_batch_status' do
    let(:batch_id) { 'test_batch_123' }
    let(:mock_response) { double('response', success?: true, body: '{"status": "complete", "printed_count": 5}') }

    before do
      allow_any_instance_of(TicketPrintClient).to receive(:get).with("print_batches/#{batch_id}").and_return(mock_response)
    end

    context 'with successful response' do
      it 'returns parsed JSON response' do
        result = BatchPrintingService.check_batch_status(batch_id)

        expect(result).to eq({ 'status' => 'complete', 'printed_count' => 5 })
      end
    end

    context 'with failed response' do
      let(:mock_response) { double('response', success?: false, body: 'Service unavailable') }

      it 'returns error message' do
        result = BatchPrintingService.check_batch_status(batch_id)

        expect(result).to eq({ error: 'Failed to get batch status: Service unavailable' })
      end
    end

    context 'with exception' do
      before do
        allow_any_instance_of(TicketPrintClient).to receive(:get).and_raise(StandardError.new('Network error'))
      end

      it 'returns error message' do
        result = BatchPrintingService.check_batch_status(batch_id)

        expect(result).to eq({ error: 'Error checking batch status: Network error' })
      end
    end
  end
end
