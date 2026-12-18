# frozen_string_literal: true

module Api
  module Scanner
    module V1
      # Base for the JSON API the usher scanner app calls. ActionController::API
      # rather than ApplicationController: no Authlogic session, cookies, CSRF,
      # layouts, CanCan or flash-and-redirect error handling. A device proves
      # itself with "Authorization: Bearer <device token>" on every request
      # except pairing. Every error is JSON with an "error" code and a
      # "message" an usher can read; unexpected errors are reported through
      # ExceptionNotifier as the rest of the app does, never echoed back.
      class BaseController < ActionController::API
        API_VERSION = 1
        BEARER_PATTERN = /\ABearer\s+(\S+)\z/i

        # Declared first: Rails tries the last-declared handler first, so the
        # specific handlers below win over this catch-all.
        RESCUE_UNEXPECTED = !(Rails.env.development? || ENV['RAILS_RAISE_ERRORS'].present?)
        rescue_from StandardError, with: :handle_exception if RESCUE_UNEXPECTED
        rescue_from ActionDispatch::Http::Parameters::ParseError do
          render_error(:bad_request, 'bad_request', 'The request body is not valid JSON.')
        end
        rescue_from ActionController::ParameterMissing do |exception|
          render_error(:unprocessable_entity, 'invalid', "Missing #{exception.param}.")
        end

        before_action :authenticate_device!

        private

        attr_reader :current_device

        def authenticate_device!
          token = request.authorization.to_s[BEARER_PATTERN, 1]
          @current_device = ScannerDevice.authenticate(token)
          return current_device.seen! if current_device

          response.headers['WWW-Authenticate'] = 'Bearer'
          render_error(:unauthorized, 'unauthorized', 'This scanner is not paired or has been revoked.')
        end

        def render_error(status, error, message)
          render json: { error: error, message: message }, status: status
        end

        def render_rate_limited
          render_error(:too_many_requests, 'rate_limited', 'Too many requests. Wait a moment and try again.')
        end

        def device_json(device)
          { id: device.id, name: device.name, venue: device.venue&.name }
        end

        def handle_exception(exception)
          Rails.logger.error "Scanner API exception: #{exception.class}: #{exception.message}"
          Rails.logger.error exception.backtrace&.join("\n")
          ExceptionNotifier.notify_exception(exception, env: request.env) if defined?(ExceptionNotifier)
          render_error(:internal_server_error, 'server_error', 'Something went wrong on the server. Try again.')
        end
      end
    end
  end
end
