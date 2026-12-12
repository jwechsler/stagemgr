require 'rails_helper'

# The test environment mounts the app at server.yml.example's sub_uri
# ("/tickets"), so the ticket page URL must carry it exactly once (see
# spec/mailers/order_mailer_sub_uri_spec.rb).
RSpec.describe DigitalTicket do
  let(:token) { 'AbCdEfGhIjKlMnOpQrStUvWxYz012-_9' }
  let(:order) { TicketOrder.new(ticket_token: token) }

  describe '.url_for' do
    it 'is the absolute ticket page URL under the mount point, once' do
      url = described_class.url_for(order)

      expect(url).to match(%r{\Ahttps?://[^/]+/tickets/t/#{Regexp.escape(token)}\z})
      expect(url).not_to include('/tickets/tickets')
    end

    it 'keeps the mount point once inside Passenger, where relative_url_root is set' do
      allow(Rails.application.routes).to receive(:relative_url_root).and_return('/tickets')

      expect(described_class.url_for(order).scan('/tickets').size).to eq(1)
    end

    it 'keeps the mount point in a worker, where relative_url_root is unset' do
      allow(Rails.application.routes).to receive(:relative_url_root).and_return(nil)

      expect(described_class.url_for(order)).to include("/tickets/t/#{token}")
    end

    it 'is nil when the order has no token' do
      expect(described_class.url_for(TicketOrder.new)).to be_nil
    end
  end

  describe '.scanner_api_url' do
    it 'is the absolute scanner API base URL under the mount point, once' do
      url = described_class.scanner_api_url

      expect(url).to match(%r{\Ahttps?://[^/]+/})
      expect(url).to end_with('/api/scanner/v1')
      expect(url.scan('/tickets').size).to eq(1)
    end

    it 'keeps the mount point once inside Passenger, where relative_url_root is set' do
      allow(Rails.application.routes).to receive(:relative_url_root).and_return('/tickets')

      expect(described_class.scanner_api_url.scan('/tickets').size).to eq(1)
    end

    it 'keeps the mount point in a worker, where relative_url_root is unset' do
      allow(Rails.application.routes).to receive(:relative_url_root).and_return(nil)

      expect(described_class.scanner_api_url).to end_with('/tickets/api/scanner/v1')
    end
  end

  # A development-only frozen "now" for the scanner API, read from
  # config/server.yml. The tracked example's test block leaves it unset.
  describe '.pretend_time' do
    def with_pretend_key(value)
      config = Rails.configuration.x.server_config.merge('scanner_pretend_time' => value)
      allow(Rails.configuration.x).to receive(:server_config).and_return(config)
    end

    it 'is nil when the key is absent' do
      expect(Rails.configuration.x.server_config).not_to have_key('scanner_pretend_time')
      expect(described_class.pretend_time).to be_nil
    end

    it 'is nil when the key is blank' do
      with_pretend_key('  ')

      expect(described_class.pretend_time).to be_nil
    end

    it 'is that moment in the app time zone for a valid date and time' do
      with_pretend_key('2027-02-17 13:00')

      pretend = described_class.pretend_time

      expect(pretend).to eq(Time.zone.local(2027, 2, 17, 13, 0))
      expect(pretend.time_zone).to eq(Time.zone)
    end

    it 'is nil and logs a warning for a value that does not parse, without raising' do
      with_pretend_key('not a time')
      allow(Rails.logger).to receive(:warn)

      expect(described_class.pretend_time).to be_nil
      expect(Rails.logger).to have_received(:warn).with(/scanner_pretend_time.*not a time/)
    end

    it 'is nil in production even for a valid date and time' do
      with_pretend_key('2027-02-17 13:00')
      allow(Rails).to receive(:env).and_return(ActiveSupport::StringInquirer.new('production'))

      expect(described_class.pretend_time).to be_nil
    end
  end

  describe '.door_list_date' do
    it 'is today when no pretend time is set' do
      travel_to(Time.zone.local(2026, 12, 11, 23, 30)) do
        expect(described_class.door_list_date).to eq(Date.new(2026, 12, 11))
      end
    end

    it 'is the pretend date when a pretend time is set' do
      allow(described_class).to receive(:pretend_time).and_return(Time.zone.local(2027, 2, 17, 13, 0))

      expect(described_class.door_list_date).to eq(Date.new(2027, 2, 17))
    end
  end

  describe '.token_from' do
    it 'takes a bare token' do
      expect(described_class.token_from(token)).to eq(token)
    end

    it 'takes a bare token with surrounding whitespace' do
      expect(described_class.token_from("  #{token}\n")).to eq(token)
    end

    it 'takes a full ticket page URL' do
      expect(described_class.token_from("https://www.example.org/tickets/t/#{token}")).to eq(token)
    end

    it 'takes a URL with a trailing slash' do
      expect(described_class.token_from("https://www.example.org/tickets/t/#{token}/")).to eq(token)
    end

    it 'takes a URL with a query string' do
      expect(described_class.token_from("https://www.example.org/tickets/t/#{token}?utm_source=mail")).to eq(token)
    end

    it 'round-trips the URL the mail carries' do
      expect(described_class.token_from(described_class.url_for(order))).to eq(order.ticket_token)
    end

    {
      'garbage' => 'not a ticket at all',
      'a blank string' => '   ',
      'nil' => nil,
      'a URL with another path' => 'https://www.example.org/tickets/orders/12345',
      'a token one character short' => 'AbCdEfGhIjKlMnOpQrStUvWxYz012-_',
      'a token one character long' => 'AbCdEfGhIjKlMnOpQrStUvWxYz012-_9X',
      'a ticket URL with a short token' => 'https://www.example.org/tickets/t/AbCdEf',
      'an unparseable URL' => 'http://exa mple.org/t/<>'
    }.each do |description, code|
      it "is nil for #{description}" do
        expect(described_class.token_from(code)).to be_nil
      end
    end
  end
end
