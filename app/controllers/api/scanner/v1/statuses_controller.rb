# frozen_string_literal: true

module Api
  module Scanner
    module V1
      # Lets the app check its token and its connection.
      class StatusesController < BaseController
        def show
          render json: { device: device_json(current_device), server_time: Time.current.iso8601,
                         api_version: API_VERSION }
        end
      end
    end
  end
end
