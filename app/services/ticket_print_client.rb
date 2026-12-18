require 'net/http'
require 'uri'
require 'json'

# The one HTTP client for a tktprint service. Paths are given without the
# leading slash or the .json suffix: client.post('print_batches', batch_id: id)
# sends POST /print_batches.json. Credentials come from the userinfo of the
# printer's service URL and are sent as HTTP Basic Auth, never logged.
#
# Every call returns a Response and never raises: an unconfigured printer, a
# non-2xx reply and a transport error all come back with success? false and
# the reason in body. Callers decide whether that is fatal.
class TicketPrintClient
  Response = Data.define(:success?, :code, :body)

  NOT_CONFIGURED = 'Tktprint service not configured'.freeze
  INVALID_SERVICE_URL = 'Tktprint service URL is not a valid URL'.freeze

  attr_reader :printer, :timeout

  # timeout: seconds to open the connection, write the request and read the
  # reply, each; nil keeps Net::HTTP's defaults.
  def initialize(printer, timeout: nil)
    @printer = printer
    @timeout = timeout
  end

  def get(path)
    request(Net::HTTP::Get, path)
  end

  def post(path, body = nil)
    request(Net::HTTP::Post, path, body || {})
  end

  def put(path, body = nil)
    request(Net::HTTP::Put, path, body || {})
  end

  private

  def request(request_class, path, body = nil)
    return Response.new(success?: false, code: nil, body: NOT_CONFIGURED) unless printer.configured?

    base_uri = URI(printer.service)
    request_path = "/#{path}.json"
    request = build_request(request_class, request_path, body, base_uri)
    response = http_for(base_uri).request(request)
    log_response(request_class, base_uri, request_path, response)
    Response.new(success?: response.code.to_i.between?(200, 299), code: response.code.to_i, body: response.body)
  rescue URI::InvalidURIError
    # The error's own message quotes the whole URL, password included.
    Rails.logger.error("Error making tktprint request for #{printer.label}: #{INVALID_SERVICE_URL}")
    Response.new(success?: false, code: nil, body: INVALID_SERVICE_URL)
  rescue StandardError => e
    Rails.logger.error("Error making tktprint request: #{e.message}")
    Response.new(success?: false, code: nil, body: e.message)
  end

  def http_for(base_uri)
    http = Net::HTTP.new(base_uri.host, base_uri.port)
    http.use_ssl = base_uri.scheme == 'https'
    if timeout
      http.open_timeout = timeout
      http.read_timeout = timeout
      http.write_timeout = timeout
    end
    http
  end

  def build_request(request_class, request_path, body, base_uri)
    request = request_class.new(request_path)
    request.body = body.to_json unless body.nil?
    request['Content-Type'] = 'application/json'
    request['Accept'] = 'application/json'
    add_basic_auth(request, base_uri)
    request
  end

  def add_basic_auth(request, base_uri)
    if base_uri.user && base_uri.password
      request.basic_auth(base_uri.user, base_uri.password)
      Rails.logger.debug { "TktPrint: Adding Basic Auth for user: #{base_uri.user}" }
    else
      Rails.logger.warn('TktPrint: No credentials found in service URL')
    end
  end

  def log_response(request_class, base_uri, request_path, response)
    Rails.logger.debug do
      method = request_class::METHOD
      "Tktprint API #{method} #{printer.label} #{base_uri.host}:#{base_uri.port}#{request_path}: #{response.code} #{response.body}"
    end
  end
end
