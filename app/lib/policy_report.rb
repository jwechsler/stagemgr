# One browser report about the content security policy
# (config/initializers/content_security_policy.rb), reduced to what may be kept:
# addresses lose their query string and fragment, and ids and ticket codes in
# them are masked. Anyone can send a report, so nothing in one is trusted.
class PolicyReport
  MASK = '…'.freeze
  MAX_LENGTH = 300
  RULE_PATTERN = /\A[a-z][a-z-]{1,40}/

  # nil when the body is not a report.
  def self.parse(body)
    report = JSON.parse(body.to_s.dup.force_encoding(Encoding::UTF_8))
    report = report['csp-report'] if report.is_a?(Hash)
    new(report) if report.is_a?(Hash)
  rescue JSON::ParserError, EncodingError
    nil
  end

  def initialize(report)
    @report = report
  end

  # What the notice log keeps.
  def to_h
    { source: source, rule: rule, page: address('document-uri'), blocked: address('blocked-uri'),
      script: address('source-file'), line: @report['line-number'].to_i }
  end

  # The directive that did not allow the source.
  def rule
    (@report['effective-directive'].presence || @report['violated-directive']).to_s[RULE_PATTERN] || 'unknown'
  end

  # The site a page tried to load from, or the browser's word for it (inline,
  # eval, data).
  def source
    uri = parsed('blocked-uri')
    return clean(@report['blocked-uri']).split(/[?#]/).first.presence || 'unknown' if uri&.host.nil?

    origin = "#{uri.scheme}://#{uri.host}"
    uri.port == uri.default_port ? origin : "#{origin}:#{uri.port}"
  end

  private

  def address(key)
    uri = parsed(key)
    return clean(@report[key]).split(/[?#]/).first.to_s if uri&.host.nil?

    clean("#{uri.scheme}://#{uri.host}#{masked_path(uri.path)}")
  end

  # A digital ticket's address is the ticket, so its code is masked by name.
  # Any other part that is a number or a long code is masked too; a file name
  # is kept.
  def masked_path(path)
    path.to_s.gsub(%r{/t/[^/]+}, "/t/#{MASK}").gsub(%r{(?<=/)[^/]+}) do |part|
      part.match?(/\A\d+(\.\w+)?\z/) || (part.match?(/\A[\w-]{20,}\z/) && part.match?(/\d/)) ? MASK : part
    end
  end

  def parsed(key)
    URI.parse(@report[key].to_s.strip)
  rescue URI::InvalidURIError
    nil
  end

  # One line of readable text.
  def clean(value)
    value.to_s.scrub('?').gsub(/[[:cntrl:]]/, ' ').strip.truncate(MAX_LENGTH)
  end
end
