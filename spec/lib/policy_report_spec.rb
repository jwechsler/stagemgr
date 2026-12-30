require 'rails_helper'

RSpec.describe PolicyReport do
  def parse(fields)
    described_class.parse({ 'csp-report' => fields }.to_json)
  end

  it 'keeps the source, the rule, the page and the script' do
    report = parse('document-uri' => 'https://www.example.org/tickets/productions?utm=1#top',
                   'effective-directive' => 'script-src-elem', 'violated-directive' => "script-src 'self'",
                   'blocked-uri' => 'https://cdn.example.net/npm/carousel.js?v=2',
                   'source-file' => 'https://www.example.org/tickets/assets/application-0123456789abcdef0123.js',
                   'line-number' => 12)

    expect(report.to_h).to eq(source: 'https://cdn.example.net', rule: 'script-src-elem',
                              page: 'https://www.example.org/tickets/productions',
                              blocked: 'https://cdn.example.net/npm/carousel.js',
                              script: 'https://www.example.org/tickets/assets/application-0123456789abcdef0123.js',
                              line: 12)
  end

  {
    'a digital ticket code' => ['/tickets/t/Abc-def_GHI', '/tickets/t/…'],
    'an order id' => ['/tickets/ticket_orders/48213/edit', '/tickets/ticket_orders/…/edit'],
    'an order id with a format' => ['/tickets/admin/orders/48213.json', '/tickets/admin/orders/…'],
    'an order uuid' => ['/seat_assignments/1b9d6bcd-bbfd-4b2d-9b5d-ab8dfbbd4bed/commit', '/seat_assignments/…/commit']
  }.each do |name, (path, masked)|
    it "masks #{name}" do
      expect(parse('document-uri' => "https://www.example.org#{path}").to_h[:page])
        .to eq("https://www.example.org#{masked}")
    end
  end

  it "keeps the browser's word for a source without an address" do
    expect(parse('blocked-uri' => 'inline', 'violated-directive' => 'script-src-attr').source).to eq('inline')
    expect(parse('blocked-uri' => 'https://example.net:8443/x').source).to eq('https://example.net:8443')
  end

  it 'reduces hostile values to one short line' do
    report = parse('document-uri' => "https://exa mple/?a=b\nsecond line#{'x' * 5000}", 'blocked-uri' => { 'a' => 1 },
                   'effective-directive' => '<script>alert(1)</script>')

    expect(report.rule).to eq('unknown')
    expect(report.to_h.values.grep(String)).to all(satisfy { |value| value.length <= 300 && value.exclude?("\n") })
  end

  it 'is nil for anything but a report' do
    ['', 'not json', '[]', '"text"', '{"csp-report": 5}', "\xFF\xFE"].each do |body|
      expect(described_class.parse(body)).to be_nil
    end
  end
end
