# frozen_string_literal: true

module Api
  module Scanner
    module V1
      # Today's digital tickets, by token digest, for answering offline.
      class DoorListsController < BaseController
        def show
          render json: DigitalTicket::DoorList.for(Date.current)
        end
      end
    end
  end
end
