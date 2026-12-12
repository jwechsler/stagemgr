# frozen_string_literal: true

module Api
  module Scanner
    module V1
      # Today's digital tickets (the pretend time's day when one is set), by token digest, for answering offline.
      class DoorListsController < BaseController
        def show
          render json: DigitalTicket::DoorList.for(DigitalTicket.door_list_date)
        end
      end
    end
  end
end
