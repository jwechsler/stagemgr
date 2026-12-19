require 'rails_helper'

RSpec.describe TicketPrinterStatus do
  # WebMock is not in the bundle, so these examples stub Net::HTTP.new with
  # one double per service host and let the real TicketPrintClient run.
  let(:main_service) { 'http://user:secret@main.tktprint.test:3000' }
  let(:annex_service) { 'http://user:hunter2@annex.tktprint.test:3000' }
  let(:main) { TicketPrinters::Printer.new(handle: 'main_box_office', label: 'Main Box Office', service: main_service) }
  let(:studio) { TicketPrinters::Printer.new(handle: 'second_counter', label: 'Second Counter', service: main_service) }
  let(:annex) { TicketPrinters::Printer.new(handle: 'annex', label: 'Annex', service: annex_service) }
  let(:unserviced) { TicketPrinters::Printer.new(handle: 'lobby', label: 'Lobby', service: nil) }
  let(:codes) { { 'main.tktprint.test' => '404', 'annex.tktprint.test' => '404' } }
  let(:sent_requests) { Hash.new { |hash, host| hash[host] = [] } }
  let(:https) { {} }
  let(:logged) { [] }

  def http_for(host)
    https[host] ||= begin
      http = instance_double(Net::HTTP, :use_ssl= => nil, :open_timeout= => nil, :read_timeout= => nil,
                                        :write_timeout= => nil)
      allow(http).to receive(:request) do |request|
        sent_requests[host] << request
        code = codes.fetch(host)
        raise Errno::ECONNREFUSED if code == :refused

        instance_double(Net::HTTPResponse, code: code, body: '')
      end
      http
    end
  end

  before do
    %i[debug info warn error].each do |level|
      allow(Rails.logger).to receive(level) { |message = nil, &block| logged << (message || block&.call).to_s }
    end
    codes.each_key { |host| http_for(host) }
    allow(Net::HTTP).to receive(:new) { |host, _port| https.fetch(host) }
  end

  describe '.check' do
    it 'returns one result per configured printer, in the order given' do
      results = described_class.check([annex, main, studio])

      expect(results.map(&:printer)).to eq([annex, main, studio])
    end

    it 'skips the CSV list and printers with no print service' do
      results = described_class.check([TicketPrinters.csv_list, main, unserviced])

      expect(results.map(&:printer)).to eq([main])
    end

    it 'returns nothing and contacts nothing when no printer has a service' do
      expect(described_class.check([TicketPrinters.csv_list, unserviced])).to eq([])
      expect(Net::HTTP).not_to have_received(:new)
    end

    it 'probes the reachability-check print batch with a GET' do
      described_class.check([main])

      request = sent_requests['main.tktprint.test'].sole
      expect(request).to be_a(Net::HTTP::Get)
      expect(request.path).to eq('/print_batches/stagemgr-reachability-check.json')
    end

    it 'sets a two-second timeout on the probe' do
      described_class.check([main])

      http = https['main.tktprint.test']
      expect(http).to have_received(:open_timeout=).with(2)
      expect(http).to have_received(:read_timeout=).with(2)
      expect(http).to have_received(:write_timeout=).with(2)
    end

    it 'probes a service shared by several printers once, and gives each printer a result' do
      results = described_class.check([main, studio, annex])

      expect(sent_requests['main.tktprint.test'].size).to eq(1)
      expect(sent_requests['annex.tktprint.test'].size).to eq(1)
      expect(results.map { |result| [result.printer, result.state] })
        .to eq([[main, :ok], [studio, :ok], [annex, :ok]])
    end

    it 'gives every printer on a shared service the state of that service' do
      codes['main.tktprint.test'] = '401'

      results = described_class.check([main, studio, annex])

      expect(results.map(&:state)).to eq(%i[unauthorized unauthorized ok])
    end

    {
      '404' => :ok, '200' => :ok,
      '401' => :unauthorized, '403' => :unauthorized
    }.each do |code, state|
      it "reads a #{code} reply as #{state}" do
        codes['main.tktprint.test'] = code

        expect(described_class.check([main]).sole.state).to eq(state)
      end
    end

    it 'reads a connection the client could not make (no code) as unreachable' do
      codes['main.tktprint.test'] = :refused

      expect(described_class.check([main]).sole.state).to eq(:unreachable)
    end

    it 'reads a probe that raises as unreachable and logs only the error class' do
      client = instance_double(TicketPrintClient, printer: main)
      allow(client).to receive(:get).and_raise(RuntimeError, "boom #{main_service}")
      allow(TicketPrintClient).to receive(:new).with(main, timeout: 2).and_return(client)

      expect(described_class.check([main]).sole.state).to eq(:unreachable)
      expect(logged).to include('TicketPrinterStatus: probe raised RuntimeError')
    end

    it 'never returns or logs a service URL or its password' do
      codes['main.tktprint.test'] = :refused
      codes['annex.tktprint.test'] = '401'

      results = described_class.check([main, annex])

      returned = results.map { |result| [result.message, result.state, result.inspect] }.flatten.join("\n")
      expect(returned).not_to include('secret', 'hunter2', main_service, annex_service)
      expect(logged.join("\n")).not_to include('secret', 'hunter2', main_service, annex_service)
    end
  end

  describe 'Result#message' do
    it 'says an unreachable printer is not responding and points to Download' do
      result = described_class::Result.new(printer: main, state: :unreachable)

      expect(result.message).to eq('Main Box Office is not responding. Use Download to get the ticket list.')
    end

    it 'says an unauthorized printer rejected the password and points to the config and Download' do
      result = described_class::Result.new(printer: main, state: :unauthorized)

      expect(result.message).to eq(
        "Main Box Office rejected Stagemgr's password. Check its service in config/ticket_print.yml. " \
        'Use Download to get the ticket list.'
      )
    end

    it 'is nil for a printer that answers' do
      expect(described_class::Result.new(printer: main, state: :ok).message).to be_nil
    end
  end
end
