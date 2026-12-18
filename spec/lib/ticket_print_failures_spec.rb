require 'rails_helper'

# Redis here is fakeredis (in-process, reset before every example), so these
# examples read and write Resque.redis directly.
RSpec.describe TicketPrintFailures do
  let(:service) { 'http://user:secret@tktprint.test:3000' }
  let(:default_printer) { TicketPrinters.default }
  let(:second_counter) { TicketPrinters.named('second_counter') }

  before do
    Rails.configuration.x.tktprint = {
      'service' => service,
      'printers' => { 'second_counter' => { 'label' => 'Second Counter' },
                      'lobby' => { 'label' => 'Lobby' } }
    }
    allow(Rails.logger).to receive(:warn)
  end

  describe '.record and .current' do
    it 'is empty when nothing has failed' do
      expect(described_class.current).to eq([])
    end

    it 'returns the failure recorded for the default printer with its time' do
      failed_at = Time.zone.local(2026, 12, 18, 19, 30)
      travel_to(failed_at) { described_class.record(default_printer) }

      travel_to(failed_at + 1.hour) do
        expect(described_class.current).to eq([TicketPrintFailures::Failure.new(printer: default_printer,
                                                                                failed_at: failed_at)])
      end
    end

    it 'returns the failure recorded for a named printer' do
      described_class.record(second_counter)

      expect(described_class.current.map(&:printer)).to eq([second_counter])
    end

    it 'lists failures newest first' do
      start = Time.zone.local(2026, 12, 18, 17, 0)
      travel_to(start) { described_class.record(second_counter) }
      travel_to(start + 1.hour) { described_class.record(default_printer) }
      travel_to(start + 30.minutes) { described_class.record(TicketPrinters.named('lobby')) }

      travel_to(start + 2.hours) do
        expect(described_class.current.map { |failure| failure.printer.label })
          .to eq(['Default printer', 'Lobby', 'Second Counter'])
      end
    end

    it 'keeps one failure per printer, the most recent' do
      start = Time.zone.local(2026, 12, 18, 17, 0)
      travel_to(start) { described_class.record(second_counter) }
      travel_to(start + 1.hour) { described_class.record(second_counter) }

      travel_to(start + 2.hours) do
        expect(described_class.current.map(&:failed_at)).to eq([start + 1.hour])
      end
    end

    it 'forgets a failure after 12 hours' do
      start = Time.zone.local(2026, 12, 18, 17, 0)
      travel_to(start) { described_class.record(second_counter) }

      travel_to(start + 11.hours + 59.minutes) { expect(described_class.current).not_to be_empty }
      travel_to(start + 12.hours + 1.minute) { expect(described_class.current).to eq([]) }
    end

    it 'leaves out a failure recorded for a printer this environment no longer defines' do
      described_class.record(second_counter)
      Rails.configuration.x.tktprint = { 'service' => service }

      expect(described_class.current).to eq([])
    end

    it 'leaves out a failure recorded for the CSV list' do
      described_class.record(TicketPrinters.csv_list)

      expect(described_class.current).to eq([])
    end

    it 'stores only the failure time, never the service URL or its password' do
      described_class.record(default_printer)

      values = Resque.redis.keys('*').map { |key| Resque.redis.get(key) }
      expect(values.size).to eq(1)
      expect(values.join).not_to include('secret')
      expect(values.join).not_to include('tktprint.test')
    end

    it 'ignores, and logs, a stored value that is not a time' do
      described_class.record(second_counter)
      key = Resque.redis.keys('*').first
      Resque.redis.set(key, 'not a time')
      described_class.record(default_printer)

      expect(described_class.current.map(&:printer)).to eq([default_printer])
      expect(Rails.logger).to have_received(:warn).with(/unreadable failure time/)
    end
  end

  describe '.clear' do
    it "removes that printer's failure only" do
      described_class.record(default_printer)
      described_class.record(second_counter)

      described_class.clear(second_counter)

      expect(described_class.current.map(&:printer)).to eq([default_printer])
    end

    it 'does nothing when the printer has no failure' do
      expect { described_class.clear(default_printer) }.not_to raise_error
      expect(described_class.current).to eq([])
    end
  end

  describe 'when Redis fails' do
    let(:redis_error) { Redis::CannotConnectError.new('Error connecting to Redis') }

    it 'logs and does not raise from record' do
      allow(Resque.redis).to receive(:set).and_raise(redis_error)

      expect { described_class.record(default_printer) }.not_to raise_error
      expect(Rails.logger).to have_received(:warn).with(/could not record print failures .*CannotConnectError/)
    end

    it 'logs and does not raise from clear' do
      allow(Resque.redis).to receive(:del).and_raise(redis_error)

      expect { described_class.clear(default_printer) }.not_to raise_error
      expect(Rails.logger).to have_received(:warn).with(/could not clear print failures/)
    end

    it 'logs and returns no failures from current' do
      allow(Resque.redis).to receive(:mget).and_raise(redis_error)

      expect(described_class.current).to eq([])
      expect(Rails.logger).to have_received(:warn).with(/could not read print failures/)
    end
  end
end
