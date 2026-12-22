# Text an anonymous buyer could type at checkout, and helpers proving that
# staff pages print it as inert text, escaped exactly once.
module HostileText
  SCRIPT = '<script>alert(1)</script>'.freeze
  IMAGE = '<img src=x onerror=alert(1)>'.freeze
  HOSTILE = "#{SCRIPT}#{IMAGE}".freeze
  ORDINARY = %(O'Brien "Smith & Co").freeze

  # The typed text is readable as text, and nothing in it became an element.
  def expect_inert(html, typed: HOSTILE, times: 1)
    doc = Nokogiri::HTML.fragment(html)

    expect(doc.css('script, img')).to be_empty, "live tag in: #{html}"
    expect(doc.xpath('.//@*[starts-with(name(), "on")]')).to be_empty, "event handler in: #{html}"
    expect(doc.text.scan(typed).size).to eq(times), "expected #{typed.inspect} as text #{times}x in: #{html}"
  end

  # One round of HTML decoding gives back what was typed.
  def expect_escaped_once(html, typed: ORDINARY, times: 1)
    expect(html).not_to match(/&amp;(?:amp|lt|gt|quot|#\d+|#x\h+);/)
    expect(html).to include('&amp;')
    expect(Nokogiri::HTML.fragment(html).text.scan(typed).size).to eq(times), "not shown as typed in: #{html}"
  end
end
