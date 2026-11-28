require 'rails_helper'
require Rails.root.join('spec/support/overflow_hold_fixtures')

# The order page Tickets box's "Wheelchair" switch: PATCH set_wheelchair
# with seat_assignment_id and accessibility (blank, transfer or wheelchair).
RSpec.describe Admin::TicketOrdersController, 'set_wheelchair', type: :controller do
  include OverflowHoldFixtures

  let(:box_office_user) { FactoryBot.create(:user, is_box_office_user: true) }
  let(:performance) { block_performance }
  let(:seats) { block_seats(performance) }
  let!(:order) { seated_order(performance, seats[:w1a], seats[:p1]) }

  before { allow(Resque).to receive(:enqueue) }

  def location(role)
    seats[role].seat.location
  end

  def switch(accessibility, assignment: seats[:w1a], on: order)
    patch :set_wheelchair, params: { id: on.id, seat_assignment_id: assignment.id, accessibility: accessibility.to_s }
  end

  describe 'as box office' do
    before { allow(controller).to receive(:current_user).and_return(box_office_user) }

    it 'turns the wheelchair on, names the held overflow seat and returns to the order' do
      switch(SeatAssignment::WHEELCHAIR)

      expect(response).to redirect_to(admin_ticket_order_path(order))
      expect(flash[:notice]).to eq("Wheelchair space set for #{location(:w1a)}. " \
                                   "Overflow seat #{location(:o1)} is now held.")
      expect(flash[:warning]).to be_nil
      expect(seats[:w1a].reload).to be_wheelchair
      expect(status_of(seats[:o1])).to eq(SeatAssignment::BROKEN)
    end

    it 'turns the wheelchair off and puts the overflow seat back on sale' do
      seats[:w1a].reload.set_wheelchair!(SeatAssignment::WHEELCHAIR)

      switch(nil)

      expect(response).to redirect_to(admin_ticket_order_path(order))
      expect(flash[:notice]).to eq("Wheelchair space removed from #{location(:w1a)}. " \
                                   "Overflow seat #{location(:o1)} is back on sale.")
      expect(seats[:w1a].reload).not_to be_wheelchair
      expect(status_of(seats[:o1])).to eq(SeatAssignment::AVAILABLE)
    end

    it 'holds the nearest seat instead, without a warning, when the overflow seat is booked on another order' do
      label_block!(seats)
      seated_order(performance, seats[:o1])

      switch(SeatAssignment::WHEELCHAIR)

      expect(flash[:notice]).to eq('Wheelchair space set for A-06. Seat A-08 is now held.')
      expect(flash[:warning]).to be_nil
      expect(status_of(seats[:o1])).to eq(SeatAssignment::ASSIGNED)
      expect(status_of(seats[:r1])).to eq(SeatAssignment::BROKEN)
    end

    it 'warns with the conflict line when the overflow seat is booked on another order and the block is full' do
      other = seated_order(performance, seats[:o1], seats[:w1b], seats[:r1])

      switch(SeatAssignment::WHEELCHAIR)

      expect(flash[:notice]).to eq("Wheelchair space set for #{location(:w1a)}.")
      expect(flash[:warning])
        .to eq("Overflow seat #{location(:o1)} is already booked on order ##{other.id}. Reseat that patron.")
      expect(seats[:w1a].reload).to be_wheelchair
    end

    it 'sets transfer, holds nothing and says so' do
      switch(SeatAssignment::TRANSFER)

      expect(response).to redirect_to(admin_ticket_order_path(order))
      expect(flash[:notice]).to eq("#{location(:w1a)}: patron transfers from a wheelchair.")
      expect(flash[:warning]).to be_nil
      expect(flash[:error]).to be_nil
      expect(seats[:w1a].reload).to be_transfer
      expect(status_of(seats[:o1])).to eq(SeatAssignment::AVAILABLE)
    end

    it 'goes from remain to transfer, puts the overflow seat back on sale and says so' do
      seats[:w1a].reload.set_wheelchair!(SeatAssignment::WHEELCHAIR)
      expect(status_of(seats[:o1])).to eq(SeatAssignment::BROKEN)

      switch(SeatAssignment::TRANSFER)

      expect(flash[:notice]).to eq("#{location(:w1a)}: patron transfers from a wheelchair. " \
                                   "Overflow seat #{location(:o1)} is back on sale.")
      expect(seats[:w1a].reload).to be_transfer
      expect(status_of(seats[:o1])).to eq(SeatAssignment::AVAILABLE)
    end

    it 'shows the refusal for an unknown value and changes nothing' do
      switch('carried')

      expect(response).to redirect_to(admin_ticket_order_path(order))
      expect(flash[:error]).to eq("That is not a wheelchair setting for seat #{location(:w1a)}.")
      expect(flash[:notice]).to be_nil
      expect(seats[:w1a].reload.accessibility).to be_nil
    end

    it 'refuses a seat from another order and changes nothing' do
      other = seated_order(performance, seats[:r1])

      switch(SeatAssignment::WHEELCHAIR, assignment: seats[:r1])

      expect(response).to redirect_to(admin_ticket_order_path(order))
      expect(flash[:error]).to eq('That seat is not on this order.')
      expect(flash[:notice]).to be_nil
      expect(seats[:r1].reload).not_to be_wheelchair
      expect(status_of(seats[:o1])).to eq(SeatAssignment::AVAILABLE)
      expect(other.seats.reload.map(&:accessibility).compact).to be_empty
    end

    it 'shows the refusal for a plain seat on the order' do
      switch(SeatAssignment::WHEELCHAIR, assignment: seats[:p1])

      expect(response).to redirect_to(admin_ticket_order_path(order))
      expect(flash[:error]).to eq("Seat #{location(:p1)} is not a wheelchair space.")
      expect(seats[:p1].reload).not_to be_wheelchair
    end

    it 'shows a friendly error and logs when the change fails unexpectedly' do
      allow(OverflowHold).to receive(:sync).and_raise(ActiveRecord::StatementInvalid, 'boom')
      allow(Rails.logger).to receive(:error)

      switch(SeatAssignment::WHEELCHAIR)

      expect(flash[:error]).to eq("Could not change the wheelchair space for #{location(:w1a)}. Please try again.")
      expect(Rails.logger).to have_received(:error).with(/Wheelchair switch failed for TicketOrder ##{order.id}/)
      expect(seats[:w1a].reload).not_to be_wheelchair
    end
  end

  describe 'as box office, for a patron in the overflow seat' do
    let!(:order) { seated_order(performance, seats[:o1]) }

    before do
      allow(controller).to receive(:current_user).and_return(box_office_user)
      label_block!(seats)
    end

    it 'turns the wheelchair on and names the neighbour held instead' do
      switch(SeatAssignment::WHEELCHAIR, assignment: seats[:o1])

      expect(response).to redirect_to(admin_ticket_order_path(order))
      expect(flash[:notice]).to eq('Wheelchair space set for A-09. Seat A-08 is now held.')
      expect(flash[:warning]).to be_nil
      expect(status_of(seats[:o1])).to eq(SeatAssignment::ASSIGNED)
      expect(status_of(seats[:r1])).to eq(SeatAssignment::BROKEN)
    end

    it 'warns with the substitute conflict line when no seat in the block is free' do
      other = seated_order(performance, seats[:w1a], seats[:w1b], seats[:r1])

      switch(SeatAssignment::WHEELCHAIR, assignment: seats[:o1])

      expect(flash[:notice]).to eq('Wheelchair space set for A-09.')
      expect(flash[:warning]).to eq("Seat A-08 is already booked on order ##{other.id}. Reseat that patron.")
      expect(seats[:o1].reload).to be_wheelchair
      expect(status_of(seats[:r1])).to eq(SeatAssignment::ASSIGNED)
    end
  end

  describe 'signed out' do
    before { allow(controller).to receive(:current_user).and_return(nil) }

    it 'is sent to log in and nothing changes' do
      switch(SeatAssignment::WHEELCHAIR)

      expect(response).to redirect_to(login_path)
      expect(seats[:w1a].reload).not_to be_wheelchair
    end
  end

  describe 'as a user without the ability' do
    before do
      allow(controller).to receive(:current_user).and_return(box_office_user)
      ability = Ability.new(box_office_user)
      ability.cannot :set_wheelchair, TicketOrder
      allow(box_office_user).to receive(:ability).and_return(ability)
    end

    it 'is refused and nothing changes' do
      switch(SeatAssignment::WHEELCHAIR)

      expect(response).to redirect_to(root_path)
      expect(seats[:w1a].reload).not_to be_wheelchair
    end
  end
end
