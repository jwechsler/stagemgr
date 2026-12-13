# frozen_string_literal: true

module Api
  module Scanner
    module V1
      # Trades the one-time pairing code from the admin pairing QR for the
      # device's bearer token. The raw token is returned here and nowhere else.
      class PairingsController < BaseController
        PAIRING_LIMIT = 10
        PAIRING_WINDOW = 1.minute

        skip_before_action :authenticate_device!
        rate_limit to: PAIRING_LIMIT, within: PAIRING_WINDOW, with: -> { render_rate_limited }

        def create
          code = params[:pairing_token]
          device, raw_token = ScannerDevice.pair!(code) if code.is_a?(String)
          return render_pairing_failed unless device

          device.seen!
          render json: { device_token: raw_token, device: device_json(device), server_time: Time.current.iso8601 },
                 status: :created
        end

        private

        def render_pairing_failed
          render_error(:unprocessable_entity, 'pairing_failed',
                       'This pairing code is not valid. Ask an administrator for a new one.')
        end
      end
    end
  end
end
