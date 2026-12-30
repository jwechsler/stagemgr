require 'rails_helper'

RSpec.describe SeatAssignmentsController, type: :controller do
  before(:each) do
    venue = FactoryBot.create(:venue)
    seat_map = FactoryBot.create(:seat_map, venue: venue)

    production = FactoryBot.create(:production, venue: venue, seat_map: seat_map)
    performance = FactoryBot.create(:performance, production: production)
    @ticket_order = FactoryBot.create(:ticket_order, :for_a_pair_of_tickets, performance: performance)
  end

  describe 'GET index' do
    it 'returns seating inventory as index' do
      get :index, params: { performance_id: @ticket_order.performance.id }, format: :json
      expect(response).to be_successful
      result = JSON.parse response.body
      expect(result.count).to eq(8) # we get all 16 sample seats back
    end
  end

  describe 'POST holds' do
    before(:each) do
      get :index, params: { performance_id: @ticket_order.performance.id }, format: :json
      @inventory = JSON.parse response.body
    end
    it 'holds a seat for an order in processing mode' do
      reservation_id = @inventory[0]['id']
      post :reserve,
           params: { performance_id: @ticket_order.performance_id, id: reservation_id, order_uuid: @ticket_order.uuid }, format: :json
      result = JSON.parse response.body
      expect(result['order_uuid']).to eq(@ticket_order.uuid)
      expect(result['status']).to eq('assigned')
      expect(SeatAssignment.find(reservation_id).status).to eq(SeatAssignment::TEMPORARY)
    end

    it 'releases a seat for an order in processing mode' do
      reservation_id = @inventory[0]['id']
      post :reserve,
           params: { performance_id: @ticket_order.performance_id, id: reservation_id, order_uuid: @ticket_order.uuid }, format: :json
      post :release,
           params: { performance_id: @ticket_order.performance_id, id: reservation_id, order_uuid: @ticket_order.uuid }, format: :json
      result = JSON.parse response.body
      expect(result['status']).to eq('available')
      expect(result['order_uuid']).to be_nil
      expect(SeatAssignment.find(reservation_id).status).to eq(SeatAssignment::AVAILABLE)
    end
  end

  # The uuid is what lets a caller act on an order's held seats, so a seat
  # someone else holds must not tell it to whoever asks for that seat.
  describe "a seat held under another order's uuid" do
    let(:seat) { SeatAssignment.where(performance_id: @ticket_order.performance_id).first }

    before { seat.update!(order_uuid: @ticket_order.uuid, status: SeatAssignment::TEMPORARY) }

    %i[reserve release].each do |action|
      it "does not disclose that uuid from #{action}" do
        post action, params: { performance_id: @ticket_order.performance_id, id: seat.id, order_uuid: SecureRandom.uuid },
                     format: :json

        expect(response.parsed_body['id']).to eq(seat.id)
        expect(response.body).not_to include(@ticket_order.uuid)
        expect(seat.reload).to have_attributes(order_uuid: @ticket_order.uuid, status: SeatAssignment::TEMPORARY)
      end
    end
  end

  # The map puts every seat missing from this list back on sale.
  describe 'the unavailable seats in an answer' do
    let(:seats) { SeatAssignment.where(performance_id: @ticket_order.performance_id).order(:id).to_a }
    let(:uuid) { SecureRandom.uuid }

    def unavailable_after(action, seat)
      post action, params: { performance_id: seat.performance_id, id: seat.id, order_uuid: uuid }, format: :json
      response.parsed_body['unavailable']
    end

    before do
      seats[0].update!(order_uuid: @ticket_order.uuid, status: SeatAssignment::TEMPORARY)
      seats[1].update!(order_uuid: nil, status: SeatAssignment::BROKEN)
    end

    it "lists another order's seat and a house-held one, not the buyer's own or an open one" do
      expect(unavailable_after(:reserve, seats[2])).to contain_exactly(seats[0].id, seats[1].id)
    end

    it "leaves out other performances' seats" do
      other = FactoryBot.create(:performance, production: @ticket_order.performance.production,
                                              performance_date: @ticket_order.performance.performance_date + 1)
      get :index, params: { performance_id: other.id }, format: :json
      SeatAssignment.where(performance_id: other.id).first.update!(status: SeatAssignment::BROKEN)

      expect(unavailable_after(:reserve, seats[2])).to contain_exactly(seats[0].id, seats[1].id)
    end
  end

  describe 'non-seat ticket class guard' do
    before(:each) do
      @performance = @ticket_order.performance
      @reservation_id = SeatAssignment.where(performance_id: @performance.id,
                                             status: SeatAssignment::AVAILABLE).first.id
    end

    def allocated_class(holds_seats:)
      tc = FactoryBot.create(:ticket_class, production: @performance.production, holds_seats: holds_seats)
      tca = @performance.ticket_class_allocations.find_or_initialize_by(ticket_class: tc)
      tca.available = true
      tca.save!
      tc
    end

    it 'rejects a class that does not hold a seat (no state left behind)' do
      tc = allocated_class(holds_seats: false)
      post :reserve,
           params: { performance_id: @performance.id, id: @reservation_id,
                     order_uuid: @ticket_order.uuid, ticket_class_id: tc.id }, format: :json
      expect(response).to have_http_status(:unprocessable_entity)
      result = JSON.parse response.body
      expect(result['status']).to eq('error')
      expect(result['message']).to include(tc.class_name)
      expect(result['message']).to include('does not reserve a seat')

      sa = SeatAssignment.find(@reservation_id)
      expect(sa.status).to eq(SeatAssignment::AVAILABLE)
      expect(sa.order_uuid).to be_blank
      expect(sa.ticket_line_item).to be_nil
    end

    it 'accepts a seat-holding class' do
      tc = allocated_class(holds_seats: true)
      post :reserve,
           params: { performance_id: @performance.id, id: @reservation_id,
                     order_uuid: @ticket_order.uuid, ticket_class_id: tc.id }, format: :json
      expect(response).to be_successful
      expect(SeatAssignment.find(@reservation_id).status).to eq(SeatAssignment::TEMPORARY)
    end

    # A double click on the class button sends two reserves for one seat.
    it 'leaves one line item when the same seat is reserved twice for a persisted order' do
      tc = allocated_class(holds_seats: true)
      2.times do
        post :reserve,
             params: { performance_id: @performance.id, id: @reservation_id,
                       order_uuid: @ticket_order.uuid, ticket_class_id: tc.id }, format: :json
        expect(response).to be_successful
      end

      tlis = TicketLineItem.where(seat_assignment_id: @reservation_id)
      expect(tlis.pluck(:order_id)).to eq([@ticket_order.id])
      expect(tlis.first.ticket_count).to eq(1)
    end
  end

  describe 'web visibility guard' do
    before(:each) do
      @performance = @ticket_order.performance
      @reservation_id = SeatAssignment.where(performance_id: @performance.id,
                                             status: SeatAssignment::AVAILABLE).first.id
    end

    def allocated_class(web_visible:)
      tc = FactoryBot.create(:ticket_class, production: @performance.production, web_visible: web_visible)
      tca = @performance.ticket_class_allocations.find_or_initialize_by(ticket_class: tc)
      tca.available = true
      tca.save!
      tc
    end

    it 'rejects a non-web-visible class without the ability (no state left behind)' do
      tc = allocated_class(web_visible: false)
      post :reserve,
           params: { performance_id: @performance.id, id: @reservation_id,
                     order_uuid: @ticket_order.uuid, ticket_class_id: tc.id }, format: :json
      expect(response).to have_http_status(:unprocessable_entity)
      result = JSON.parse response.body
      expect(result['status']).to eq('error')
      expect(result['message']).to include(tc.class_name)
      expect(result['message']).to include('not available for online purchase')

      sa = SeatAssignment.find(@reservation_id)
      expect(sa.status).to eq(SeatAssignment::AVAILABLE)
      expect(sa.order_uuid).to be_blank
      expect(sa.ticket_line_item).to be_nil
    end

    it 'accepts a non-web-visible class for a user with view_backend_classes (box office)' do
      allow(controller).to receive(:can?).and_call_original
      allow(controller).to receive(:can?).with(:view_backend_classes, TicketClassAllocation).and_return(true)
      tc = allocated_class(web_visible: false)
      post :reserve,
           params: { performance_id: @performance.id, id: @reservation_id,
                     order_uuid: @ticket_order.uuid, ticket_class_id: tc.id }, format: :json
      expect(response).to be_successful
      expect(SeatAssignment.find(@reservation_id).status).to eq(SeatAssignment::TEMPORARY)
    end

    it 'accepts a web-visible class anonymously' do
      tc = allocated_class(web_visible: true)
      post :reserve,
           params: { performance_id: @performance.id, id: @reservation_id,
                     order_uuid: @ticket_order.uuid, ticket_class_id: tc.id }, format: :json
      expect(response).to be_successful
      expect(SeatAssignment.find(@reservation_id).status).to eq(SeatAssignment::TEMPORARY)
    end
  end

  describe 'zoned pricing enforcement' do
    before(:each) do
      @performance = @ticket_order.performance
      @reservation_id = SeatAssignment.where(performance_id: @performance.id,
                                             status: SeatAssignment::AVAILABLE).first.id
    end

    def allocated_class(zone_id)
      tc = FactoryBot.create(:ticket_class, production: @performance.production, zone_id: zone_id)
      tca = @performance.ticket_class_allocations.find_or_initialize_by(ticket_class: tc)
      tca.available = true
      tca.save!
      tc
    end

    it 'rejects a class whose zone does not match the seat (no state left behind)' do
      tc = allocated_class('B') # seats default to zone "A"
      post :reserve,
           params: { performance_id: @performance.id, id: @reservation_id,
                     order_uuid: @ticket_order.uuid, ticket_class_id: tc.id }, format: :json
      expect(response).to have_http_status(:unprocessable_entity)
      result = JSON.parse response.body
      expect(result['status']).to eq('error')
      expect(result['message']).to include('zone A')

      sa = SeatAssignment.find(@reservation_id)
      expect(sa.status).to eq(SeatAssignment::AVAILABLE)
      expect(sa.order_uuid).to be_blank
      expect(sa.ticket_line_item).to be_nil
    end

    it 'accepts a class whose zone matches the seat' do
      tc = allocated_class('A')
      post :reserve,
           params: { performance_id: @performance.id, id: @reservation_id,
                     order_uuid: @ticket_order.uuid, ticket_class_id: tc.id }, format: :json
      expect(response).to be_successful
      expect(SeatAssignment.find(@reservation_id).status).to eq(SeatAssignment::TEMPORARY)
    end

    it 'accepts a wildcard class for any seat zone' do
      seat = SeatAssignment.find(@reservation_id).seat
      seat.update!(zone: 'Q9')
      tc = allocated_class('*')
      post :reserve,
           params: { performance_id: @performance.id, id: @reservation_id,
                     order_uuid: @ticket_order.uuid, ticket_class_id: tc.id }, format: :json
      expect(response).to be_successful
      expect(SeatAssignment.find(@reservation_id).status).to eq(SeatAssignment::TEMPORARY)
    end

    describe 'reseating (classless reserve with releasing seats)' do
      before(:each) do
        # Simulate a reseat in progress: one of the order's seats is being
        # released and carries a zone-A-only ticket class.
        @releasing_class = allocated_class('A')
        releasing_sa = SeatAssignment.where(performance_id: @performance.id,
                                            status: SeatAssignment::AVAILABLE).first
        releasing_sa.update!(order_uuid: @ticket_order.uuid, ticket_class_id: @releasing_class.id,
                             status: SeatAssignment::RELEASING)
        @releasing_sa = releasing_sa
        @target = SeatAssignment.where(performance_id: @performance.id,
                                       status: SeatAssignment::AVAILABLE).first
      end

      it 'rejects a replacement seat in a zone the releasing classes do not serve' do
        @target.seat.update!(zone: 'B')
        post :reserve,
             params: { performance_id: @performance.id, id: @target.id,
                       order_uuid: @ticket_order.uuid }, format: :json
        expect(response).to have_http_status(:unprocessable_entity)
        expect(JSON.parse(response.body)['message']).to include('zone B')
        expect(@target.reload.status).to eq(SeatAssignment::AVAILABLE)
      end

      it 'accepts a replacement seat in the zone the releasing class serves' do
        expect(@target.seat.zone).to eq('A')
        post :reserve,
             params: { performance_id: @performance.id, id: @target.id,
                       order_uuid: @ticket_order.uuid }, format: :json
        expect(response).to be_successful
        expect(@target.reload.status).to eq(SeatAssignment::TEMPORARY)
      end

      it 'keeps the class of a releasing seat that is picked again' do
        post :reserve,
             params: { performance_id: @performance.id, id: @releasing_sa.id,
                       order_uuid: @ticket_order.uuid }, format: :json
        expect(response).to be_successful
        expect(@releasing_sa.reload).to have_attributes(status: SeatAssignment::TEMPORARY,
                                                        ticket_class_id: @releasing_class.id)
      end
    end
  end

  # Add to Order holds seats TEMPORARY under a settled order's uuid; only
  # TicketOrderAddition may turn them into (paid) line items, and the order's
  # paid seats must never be dropped from here.
  describe 'settled-order guard' do
    before(:each) do
      @settled = FactoryBot.create(:ticket_order, :for_a_pair_of_tickets, :paid_with_credit_card,
                                   performance: @ticket_order.performance)
      @seat_class_id = @settled.ticket_line_items.first.ticket_class_id
      @free_seat = SeatAssignment.where(performance_id: @settled.performance_id,
                                        status: SeatAssignment::AVAILABLE).first
    end

    def reserve(seat)
      post :reserve, params: { performance_id: @settled.performance_id, id: seat.id,
                               order_uuid: @settled.uuid, ticket_class_id: @seat_class_id }, format: :json
    end

    def release(seat)
      post :release, params: { performance_id: @settled.performance_id, id: seat.id,
                               order_uuid: @settled.uuid }, format: :json
    end

    it 'holds a seat for a settled order without creating a line item' do
      expect(@settled).to be_settled
      expect { reserve(@free_seat) }.not_to(change { TicketLineItem.where(order_id: @settled.id).count })
      expect(@free_seat.reload.status).to eq(SeatAssignment::TEMPORARY)
      expect(@free_seat.order_uuid).to eq(@settled.uuid)
    end

    it 'releases a TEMPORARY pick on a settled order' do
      reserve(@free_seat)
      release(@free_seat)

      expect(@free_seat.reload.status).to eq(SeatAssignment::AVAILABLE)
    end

    it 'refuses to release an ASSIGNED seat of a settled order' do
      paid_seat = @settled.seats.reload.find { |sa| sa.status == SeatAssignment::ASSIGNED }

      expect { release(paid_seat) }.not_to(change { TicketLineItem.where(order_id: @settled.id).count })
      expect(paid_seat.reload.status).to eq(SeatAssignment::ASSIGNED)
      expect(paid_seat.order_uuid).to eq(@settled.uuid)
    end
  end

  # The ticket-class dialog's wheelchair radios post accessible=wheelchair
  # (remains in the chair) or accessible=transfer; only a featured seat
  # (wheelchair, removable or overflow) may store either.
  describe 'wheelchair accessibility on reserve' do
    before(:each) do
      @performance = @ticket_order.performance
      @seat_class_id = @ticket_order.ticket_line_items.first.ticket_class_id
      @sa = SeatAssignment.where(performance_id: @performance.id,
                                 status: SeatAssignment::AVAILABLE).first
    end

    def give_seat(feature, block_code: nil)
      @sa.seat.update!(feature: feature, block_code: block_code)
    end

    def reserve(extra = {})
      post :reserve,
           params: { performance_id: @performance.id, id: @sa.id, order_uuid: @ticket_order.uuid,
                     ticket_class_id: @seat_class_id }.merge(extra), format: :json
      expect(response).to be_successful
      expect(@sa.reload.status).to eq(SeatAssignment::TEMPORARY)
    end

    it 'stores wheelchair on a wheelchair seat when the patron asks for it' do
      give_seat(Seat::WHEELCHAIR)
      reserve(accessible: 'wheelchair')
      expect(@sa.accessibility).to eq(SeatAssignment::WHEELCHAIR)
      expect(@sa).to be_wheelchair
    end

    it 'stores wheelchair on a removable seat when the patron asks for it' do
      give_seat(Seat::REMOVABLE)
      reserve(accessible: 'wheelchair')
      expect(@sa.accessibility).to eq(SeatAssignment::WHEELCHAIR)
    end

    it 'stores nothing on an ordinary seat even when asked' do
      give_seat(nil)
      reserve(accessible: 'wheelchair')
      expect(@sa.accessibility).to be_nil
    end

    it 'stores wheelchair on an overflow seat when the patron asks for it' do
      give_seat(Seat::OVERFLOW, block_code: 'W1')
      reserve(accessible: 'wheelchair')
      expect(@sa.accessibility).to eq(SeatAssignment::WHEELCHAIR)
    end

    it 'stores transfer on a wheelchair seat' do
      give_seat(Seat::WHEELCHAIR, block_code: 'W1')
      reserve(accessible: 'transfer')
      expect(@sa.accessibility).to eq(SeatAssignment::TRANSFER)
      expect(@sa).to be_transfer
      expect(@sa).not_to be_wheelchair
    end

    it 'stores transfer on a removable seat' do
      give_seat(Seat::REMOVABLE, block_code: 'W1')
      reserve(accessible: 'transfer')
      expect(@sa.accessibility).to eq(SeatAssignment::TRANSFER)
    end

    it 'stores transfer on an overflow seat' do
      give_seat(Seat::OVERFLOW, block_code: 'W1')
      reserve(accessible: 'transfer')
      expect(@sa.accessibility).to eq(SeatAssignment::TRANSFER)
    end

    it 'stores nothing on an ordinary seat when transfer is asked' do
      give_seat(nil)
      reserve(accessible: 'transfer')
      expect(@sa.accessibility).to be_nil
    end

    it 'stores nothing on an overflow seat for an unknown value' do
      give_seat(Seat::OVERFLOW, block_code: 'W1')
      reserve(accessible: 'carried')
      expect(@sa.accessibility).to be_nil
    end

    it 'stores nothing on a wheelchair seat when the box is unticked (blank param)' do
      give_seat(Seat::WHEELCHAIR)
      reserve(accessible: '')
      expect(@sa.accessibility).to be_nil
    end

    it 'stores nothing on a wheelchair seat when the param is missing' do
      give_seat(Seat::WHEELCHAIR)
      reserve
      expect(@sa.accessibility).to be_nil
    end

    it 'stores nothing on a wheelchair seat for any other value' do
      give_seat(Seat::WHEELCHAIR)
      reserve(accessible: 'yes')
      expect(@sa.accessibility).to be_nil
    end
  end

  # An overflow seat held by the house (N/A, OverflowHold) is never for sale.
  describe 'reserve on a house-held seat' do
    it 'does not put the seat in the cart' do
      performance = @ticket_order.performance
      sa = SeatAssignment.where(performance_id: performance.id, status: SeatAssignment::AVAILABLE).first
      sa.update_columns(status: SeatAssignment::BROKEN)

      post :reserve,
           params: { performance_id: performance.id, id: sa.id, order_uuid: @ticket_order.uuid,
                     ticket_class_id: @ticket_order.ticket_line_items.first.ticket_class_id }, format: :json

      expect(sa.reload).to have_attributes(status: SeatAssignment::BROKEN, order_uuid: nil)
      expect(response.parsed_body['status']).not_to eq('assigned')
    end
  end
  # The HTML map is publicly routed: staff markers follow the signed-in
  # user's ability, never a param.
  describe 'GET index (HTML) staff markers' do
    render_views

    before(:each) do
      @performance = @ticket_order.performance
      @sa = SeatAssignment.where(performance_id: @performance.id, status: SeatAssignment::AVAILABLE).first
      @sa.seat.update!(feature: Seat::REMOVABLE, block_code: 'QX7')
    end

    def get_map(extra = {})
      get :index, params: { performance_id: @performance.id, ticket_order_uuid: SecureRandom.uuid }.merge(extra)
      expect(response).to be_successful
      response.body
    end

    it 'shows no staff markers to a signed-out visitor, even when asked by param' do
      allow(controller).to receive(:current_user).and_return(nil)

      body = get_map(staff_view: 'true')

      expect(body).to include('seatingmap')
      ['seat--removable', '<title', 'Removable', 'QX7'].each { |text| expect(body).not_to include(text) }
    end

    it 'shows the staff markers to a user who may see backend classes' do
      allow(controller).to receive(:current_user).and_return(FactoryBot.create(:user, is_box_office_user: true))

      body = get_map

      expect(body).to include('seat--removable', 'Removable', "#{@sa.seat.location} · removable · block QX7")
    end
  end
end
