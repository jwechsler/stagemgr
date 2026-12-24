# What a request in the admin area came back with, and matchers for the five
# outcomes the request matrix uses.
#
# The application rescues every error and redirects, so a redirect alone does
# not say a request was refused: each matcher also looks at the flash and at
# whether ExceptionNotifier was told about an error. Include
# AuthorizationMatrix::RequestHelpers in a request spec, make the request,
# then:
#
#   expect(matrix_outcome).to be_admin_denied
module AuthorizationMatrix
  DENIED_ALERT = 'You are not authorized to access this page.'.freeze
  EXPIRED_ALERT = 'Your session has expired. Please log in again.'.freeze

  Outcome = Struct.new(:status, :location, :alert, :error, :raised, :notified, :page) do
    def redirect_to?(path)
      (300..399).cover?(status) && location.present? && URI.parse(location).path == path
    end

    def denied?
      redirect_to?('/') && alert == DENIED_ALERT && error.nil? && quiet?
    end

    # A full-page request is sent to the login page. Anything else (JSON, a
    # script request, XML) cannot follow a redirect to a form and gets a bare
    # 401 instead.
    def login?
      return status == 401 && location.nil? && quiet? if page == false

      redirect_to?('/login') && alert == EXPIRED_ALERT && quiet?
    end

    # The action ran: no error was raised or reported, and the answer is not
    # one of the ways a request is turned away (the login page, or the front
    # page with a message).
    def authorized?
      quiet? && !redirect_to?('/login') && alert != DENIED_ALERT && !turned_away? &&
        ((200..399).cover?(status) || status == 422)
    end

    def turned_away?
      redirect_to?('/') && (alert.present? || error.present?)
    end

    # A 404, or the application's own handling of a record that does not exist.
    def not_found?
      return false if raised

      status == 404 || (notified.size == 1 && notified.first.is_a?(ActiveRecord::RecordNotFound))
    end

    def no_action?
      raised.is_a?(AbstractController::ActionNotFound) || raised.is_a?(ActionController::RoutingError)
    end

    def quiet?
      raised.nil? && notified.empty?
    end

    # What a visitor can tell apart.
    def signature
      [status, location, alert, error]
    end

    def to_s
      parts = ["status #{status.inspect}", "location #{location.inspect}", "alert #{alert.inspect}",
               "error #{error.inspect}"]
      parts << "raised #{raised.class}: #{raised.message.to_s[0, 200]}" if raised
      parts << "notified #{notified.map(&:class).join(', ')}" if notified.any?
      parts.join(', ')
    end
  end

  module RequestHelpers
    def self.included(base)
      base.before do
        @matrix_notified = []
        allow(ExceptionNotifier).to receive(:notify_exception) { |error, *| @matrix_notified << error }
      end
    end

    # The outcome of the request just made.
    def matrix_outcome(raised = nil)
      notified = @matrix_notified.dup
      @matrix_notified.clear
      return Outcome.new(nil, nil, nil, nil, raised, notified) if raised

      Outcome.new(response.status, response.location, flash[:alert], flash[:error], nil, notified, full_page?)
    end

    # Whether the request just made asked for a page a browser shows whole.
    def full_page?
      request.format.html? && !request.xhr?
    end

    # Makes the request and returns its outcome. A route with no action
    # behind it raises instead of answering; that is an outcome too, and so
    # is any other error the application lets through.
    def matrix_request(verb, path, **)
      process(verb, path, **)
      matrix_outcome
    rescue StandardError => e
      matrix_outcome(e)
    end
  end
end

{ be_admin_denied: :denied?, be_sent_to_login: :login?, be_authorized: :authorized?,
  be_admin_not_found: :not_found?, be_unrouted_action: :no_action? }.each do |matcher, predicate|
  RSpec::Matchers.define matcher do
    match { |outcome| outcome.public_send(predicate) }
    failure_message { |outcome| "expected the request to #{description}, got #{outcome}" }
    failure_message_when_negated { |outcome| "expected the request not to #{description}, got #{outcome}" }
  end
end

RSpec::Matchers.define :have_matrix_outcome do |expected|
  predicates = { ok: :authorized?, login: :login?, denied: :denied?, not_found: :not_found?,
                 no_action: :no_action? }
  match { |outcome| outcome.public_send(predicates.fetch(expected)) }
  failure_message { |outcome| "expected outcome #{expected.inspect}, got #{outcome}" }
end
