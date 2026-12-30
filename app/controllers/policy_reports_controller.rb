# Receives the browsers' reports about the content security policy. Browsers
# send them on their own, without a session or a form token, so this uses
# neither. The NoticeDigest job emails what is written down here.
class PolicyReportsController < ActionController::API
  KIND = 'policy-reports'.freeze
  MAX_BYTES = 10.kilobytes
  MAX_PER_MINUTE = 60

  def create
    body = request.body.read(MAX_BYTES + 1).to_s
    return head :payload_too_large if body.bytesize > MAX_BYTES

    report = PolicyReport.parse(body)
    return head :bad_request if report.nil?

    NoticeLog.write(KIND, report.to_h) if within_limit?
    head :no_content
  end

  private

  # Reports past the limit are accepted but not written down.
  def within_limit?
    Rack::Attack.cache.count("#{KIND}:#{request.ip}", 60) <= MAX_PER_MINUTE
  end
end
