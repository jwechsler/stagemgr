require 'rails_helper'

RSpec.describe TicketPrintClient do
  # WebMock is not in the bundle, so these examples stub Net::HTTP.new and
  # capture the real Net::HTTPRequest the client builds and sends.
  let(:service) { 'http://test:secret@tktprint.test:3001' }
  let(:printer) { TicketPrinters::Printer.new(handle: 'lobby', label: 'Lobby', service: service) }
  let(:client) { described_class.new(printer) }
  let(:http) { instance_double(Net::HTTP, :use_ssl= => nil) }
  let(:http_response) { instance_double(Net::HTTPOK, code: '200', body: '{"status":"ok"}') }
  let(:sent_requests) { [] }

  before do
    allow(Rails.logger).to receive(:warn)
    allow(Rails.logger).to receive(:error)
    allow(Rails.logger).to receive(:debug)
    allow(Net::HTTP).to receive(:new).and_return(http)
    allow(http).to receive(:request) do |request|
      sent_requests << request
      http_response
    end
  end

  def sent_request
    expect(sent_requests.size).to eq(1)
    sent_requests.first
  end

  describe 'request building' do
    it 'sends the path with a leading slash and a .json suffix' do
      client.get('print_batches/42')

      expect(sent_request.path).to eq('/print_batches/42.json')
    end

    it 'connects to the host and port of the service URL' do
      client.get('status')

      expect(Net::HTTP).to have_received(:new).with('tktprint.test', 3001)
    end

    it 'sends a GET without a body' do
      client.get('status')

      expect(sent_request).to be_a(Net::HTTP::Get)
      expect(sent_request.body).to be_nil
    end

    it 'sends a POST with the body as JSON' do
      client.post('print_batches', { batch_id: 'test' })

      expect(sent_request).to be_a(Net::HTTP::Post)
      expect(sent_request.body).to eq('{"batch_id":"test"}')
    end

    it 'sends a POST with an empty JSON object when the body is nil' do
      client.post('print_batches')

      expect(sent_request.body).to eq('{}')
    end

    it 'sends a PUT with the body as JSON' do
      client.put('print_batches/42', { status: 'closed' })

      expect(sent_request).to be_a(Net::HTTP::Put)
      expect(sent_request.body).to eq('{"status":"closed"}')
    end

    it 'sends a PUT with an empty JSON object when the body is nil' do
      client.put('print_batches/42', nil)

      expect(sent_request.body).to eq('{}')
    end

    it 'sends JSON content type and accept headers' do
      client.post('print_batches', { batch_id: 'test' })

      expect(sent_request['Content-Type']).to eq('application/json')
      expect(sent_request['Accept']).to eq('application/json')
    end
  end

  describe 'authentication' do
    it 'sends Basic Auth from the userinfo of the service URL' do
      client.post('print_batches', { batch_id: 'test' })

      expect(sent_request['Authorization']).to eq("Basic #{Base64.strict_encode64('test:secret')}")
    end

    it 'does not log a missing-credentials warning when the URL has credentials' do
      client.get('status')

      expect(Rails.logger).not_to have_received(:warn)
    end

    context 'when the service URL has no credentials' do
      let(:service) { 'http://tktprint.test:3001' }

      it 'still sends the request without an Authorization header' do
        client.get('status')

        expect(sent_request['Authorization']).to be_nil
      end

      it 'logs a warning' do
        client.get('status')

        expect(Rails.logger).to have_received(:warn).with('TktPrint: No credentials found in service URL')
      end
    end
  end

  describe 'SSL' do
    it 'turns SSL off for an http service URL' do
      client.get('status')

      expect(http).to have_received(:use_ssl=).with(false)
    end

    context 'with an https service URL' do
      let(:service) { 'https://test:secret@tktprint.test' }

      it 'turns SSL on and uses the https default port' do
        client.get('status')

        expect(http).to have_received(:use_ssl=).with(true)
        expect(Net::HTTP).to have_received(:new).with('tktprint.test', 443)
      end
    end
  end

  describe 'timeouts' do
    let(:http) do
      instance_double(Net::HTTP, :use_ssl= => nil, :open_timeout= => nil, :read_timeout= => nil,
                                 :write_timeout= => nil)
    end

    it 'sets the open, read and write timeouts when given one' do
      described_class.new(printer, timeout: 2).get('status')

      expect(http).to have_received(:open_timeout=).with(2)
      expect(http).to have_received(:read_timeout=).with(2)
      expect(http).to have_received(:write_timeout=).with(2)
    end

    it "leaves Net::HTTP's default timeouts alone without one" do
      client.get('status')

      expect(http).not_to have_received(:open_timeout=)
      expect(http).not_to have_received(:read_timeout=)
      expect(http).not_to have_received(:write_timeout=)
    end

    it 'exposes the timeout it was given, nil by default' do
      expect(described_class.new(printer, timeout: 2).timeout).to eq(2)
      expect(client.timeout).to be_nil
    end
  end

  describe 'responses' do
    it 'returns success with the integer code and body for a 2xx reply' do
      result = client.get('status')

      expect(result.success?).to be true
      expect(result.code).to eq(200)
      expect(result.body).to eq('{"status":"ok"}')
    end

    it 'returns success for a 201 reply' do
      allow(http_response).to receive(:code).and_return('201')

      expect(client.post('print_batches', { batch_id: 'test' }).success?).to be true
    end

    it 'returns failure with the code and body for a non-2xx reply' do
      allow(http_response).to receive_messages(code: '422', body: '{"error":"batch closed"}')

      result = client.put('print_batches/42', { status: 'closed' })

      expect(result.success?).to be false
      expect(result.code).to eq(422)
      expect(result.body).to eq('{"error":"batch closed"}')
    end

    it 'returns failure for a 3xx reply' do
      allow(http_response).to receive_messages(code: '302', body: '')

      expect(client.get('status').success?).to be false
    end

    it 'returns failure with the message and does not raise when the connection is refused' do
      allow(http).to receive(:request).and_raise(Errno::ECONNREFUSED)

      result = nil
      expect { result = client.get('status') }.not_to raise_error

      expect(result.success?).to be false
      expect(result.code).to be_nil
      expect(result.body).to eq(Errno::ECONNREFUSED.new.message)
    end

    it 'returns failure with the message and logs an error on any transport error' do
      allow(http).to receive(:request).and_raise(StandardError.new('Network timeout'))

      result = client.get('test')

      expect(result.success?).to be false
      expect(result.body).to eq('Network timeout')
      expect(Rails.logger).to have_received(:error).with(/Error making tktprint request: Network timeout/)
    end
  end

  # URI::InvalidURIError quotes the whole URL, password included.
  context 'when the service URL is malformed' do
    let(:service) { 'https://user:pa ss@ticket.example.org' }

    it 'returns failure with the invalid-URL body and no code' do
      result = nil
      expect { result = client.get('status') }.not_to raise_error

      expect(result.success?).to be false
      expect(result.code).to be_nil
      expect(result.body).to eq(TicketPrintClient::INVALID_SERVICE_URL)
    end

    it 'keeps the password out of the body and the error log' do
      logged = []
      allow(Rails.logger).to receive(:error) { |message| logged << message }

      result = client.post('print_batches', { batch_id: 'test' })

      expect(result.body).not_to include('pa ss')
      expect(logged).not_to be_empty
      expect(logged.join("\n")).not_to include('pa ss', 'ticket.example.org')
      expect(Net::HTTP).not_to have_received(:new)
    end
  end

  context 'when the printer is not configured' do
    let(:service) { nil }

    it 'returns failure with a not-configured body and no code' do
      result = client.get('test')

      expect(result.success?).to be false
      expect(result.code).to be_nil
      expect(result.body).to eq('Tktprint service not configured')
    end

    it 'does not attempt an HTTP request' do
      client.post('print_batches', { batch_id: 'test' })

      expect(Net::HTTP).not_to have_received(:new)
    end
  end

  context 'with the default printer resolved from config' do
    it 'sends to the default service' do
      Rails.configuration.x.tktprint = { 'service' => 'http://test:secret@localhost:3001' }

      described_class.new(TicketPrinters.default).post('print_batches', { batch_id: 'test' })

      expect(Net::HTTP).to have_received(:new).with('localhost', 3001)
      expect(sent_request['Authorization']).to eq("Basic #{Base64.strict_encode64('test:secret')}")
    end

    it 'returns not configured without HTTP when the default service is blank' do
      Rails.configuration.x.tktprint = { 'service' => '' }

      result = described_class.new(TicketPrinters.default).get('test')

      expect(result.success?).to be false
      expect(result.body).to eq('Tktprint service not configured')
      expect(Net::HTTP).not_to have_received(:new)
    end
  end
end
