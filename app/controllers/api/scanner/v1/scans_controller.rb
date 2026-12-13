# frozen_string_literal: true

module Api
  module Scanner
    module V1
      # Live scans, and the phone's offline queue uploaded as a batch. Every
      # scan outcome, not_valid included, is a 200: the request worked and the
      # usher needs the body. Only a malformed request is an error.
      class ScansController < BaseController
        # Sized for a busy door: one phone scanning every couple of seconds
        # stays far below it. Keyed by device, not IP, since several phones
        # share one NAT address. A batch upload counts as one request.
        SCAN_LIMIT = 120
        SCAN_WINDOW = 1.minute
        MAX_BATCH_SIZE = 500
        MAX_CLIENT_SCAN_ID_LENGTH = 255 # ticket_scans.client_scan_id column
        # A full timestamp: a bare date, or a time without an offset, would be
        # silently read as local time.
        TIMESTAMP_WITH_OFFSET = /\A\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}(\.\d+)?(Z|[+-]\d{2}:\d{2})\z/
        SCANNED_AT_MESSAGE = 'scanned_at must be an ISO 8601 time with a UTC offset.'
        private_constant :SCANNED_AT_MESSAGE

        rate_limit to: SCAN_LIMIT, within: SCAN_WINDOW, by: -> { current_device.id },
                   with: -> { render_rate_limited }

        def create
          input, problem = scan_input(params, offline: false)
          return render_error(:unprocessable_entity, 'invalid', problem) if problem

          render json: DigitalTicket::Scan.call(device: current_device, offline: false, **input).to_h
        end

        def batch
          items = params[:scans]
          return render_error(:unprocessable_entity, 'invalid', 'scans must be a list.') unless items.is_a?(Array)
          return render_batch_too_large if items.size > MAX_BATCH_SIZE

          render json: { results: items.map { |item| batch_result(item) } }
        end

        private

        def batch_result(item)
          client_scan_id = item[:client_scan_id] if item.respond_to?(:key?)
          input, problem = scan_input(item, offline: true)
          return { client_scan_id: client_scan_id, error: 'invalid', message: problem } if problem

          outcome = DigitalTicket::Scan.call(device: current_device, offline: true, **input)
          { client_scan_id: client_scan_id }.merge(outcome.to_h)
        end

        # [scan arguments, nil] or [nil, message]. The offline queue must
        # carry when each scan happened and an id that makes a retry safe.
        def scan_input(source, offline:)
          return [nil, 'Each scan must be an object.'] unless source.respond_to?(:key?)

          code = source[:ticket_token]
          return [nil, 'ticket_token is missing.'] unless code.is_a?(String) && code.present?

          client_scan_id, problem = client_scan_id_from(source[:client_scan_id], required: offline)
          return [nil, problem] if problem

          scanned_at, problem = scanned_at_from(source[:scanned_at], required: offline)
          return [nil, problem] if problem

          [{ code: code, scanned_at: scanned_at, client_scan_id: client_scan_id }, nil]
        end

        def client_scan_id_from(value, required:)
          return [nil, required ? 'client_scan_id is missing.' : nil] if value.blank?
          return [nil, 'client_scan_id must be a string.'] unless value.is_a?(String)
          return [nil, 'client_scan_id is too long.'] if value.length > MAX_CLIENT_SCAN_ID_LENGTH

          [value, nil]
        end

        def scanned_at_from(value, required:)
          if value.blank?
            return required ? [nil, 'scanned_at is missing.'] : [Time.current, nil]
          end
          return [nil, SCANNED_AT_MESSAGE] unless value.is_a?(String) && value.match?(TIMESTAMP_WITH_OFFSET)

          [Time.zone.iso8601(value), nil]
        rescue ArgumentError
          [nil, SCANNED_AT_MESSAGE]
        end

        def render_batch_too_large
          # 413; Rack 2 names it :payload_too_large (Rack 3.1: :content_too_large).
          render_error(:payload_too_large, 'batch_too_large',
                       "Send at most #{MAX_BATCH_SIZE} scans per request; split the queue and try again.")
        end
      end
    end
  end
end
