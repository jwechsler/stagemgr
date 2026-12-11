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
