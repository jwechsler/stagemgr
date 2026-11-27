require 'rails_helper'

RSpec.describe SeatAssignment, type: :model do
  describe '#wheelchair?' do
    it 'is true when the seat is booked for a patron staying in their wheelchair' do
      expect(described_class.new(accessibility: SeatAssignment::WHEELCHAIR).wheelchair?).to be true
    end

    it 'is false when accessibility is nil' do
      expect(described_class.new(accessibility: nil).wheelchair?).to be false
    end

    it 'is false when accessibility is blank' do
      expect(described_class.new(accessibility: '').wheelchair?).to be false
    end
  end

  # wheelchair? is remain only; transfer? the patron moves into the seat;
  # wheelchair_user? either. An unknown stored value counts as neither.
  describe 'wheelchair state predicates' do
    {
      'wheelchair' => { wheelchair?: true, transfer?: false, wheelchair_user?: true },
      'transfer' => { wheelchair?: false, transfer?: true, wheelchair_user?: true },
      nil => { wheelchair?: false, transfer?: false, wheelchair_user?: false },
      '' => { wheelchair?: false, transfer?: false, wheelchair_user?: false },
      'yes' => { wheelchair?: false, transfer?: false, wheelchair_user?: false }
    }.each do |value, expected|
      it "answers #{expected} for accessibility #{value.inspect}" do
        sa = described_class.new(accessibility: value)

        expect(expected.keys.index_with { |predicate| sa.public_send(predicate) }).to eq(expected)
      end
    end
  end

  describe '.accessibility_value' do
    it 'passes the two stored values through' do
      expect(described_class.accessibility_value('wheelchair')).to eq(SeatAssignment::WHEELCHAIR)
      expect(described_class.accessibility_value('transfer')).to eq(SeatAssignment::TRANSFER)
    end

    it 'is nil for blank, nil and unknown values' do
      [nil, '', 'yes', 'true', 'Wheelchair'].each do |value|
        expect(described_class.accessibility_value(value)).to be_nil, "#{value.inspect} was accepted"
      end
    end

    it 'describes each state for staff' do
      expect(SeatAssignment::ACCESSIBILITY_DESCRIPTIONS)
        .to eq('wheelchair' => 'remains in wheelchair', 'transfer' => 'transfers to seat', nil => 'not in use')
    end
  end

  describe '.release_temporary_holds_for_performance' do
    let(:production) { FactoryBot.create(:production_with_reserved_seating) }
    let(:performance1) do
      FactoryBot.create(:reserved_seating, production: production, performance_date: Date.current + 1.day,
                                           performance_time: Time.parse('19:00'))
    end
    let(:performance2) do
      FactoryBot.create(:reserved_seating, production: production, performance_date: Date.current + 2.days,
                                           performance_time: Time.parse('19:00'))
    end
    let(:seat_map) { performance1.production.seat_map }

    before do
      # Ensure performances have seat assignments
      SeatAssignment.available_seat_assignments(performance1)
      SeatAssignment.available_seat_assignments(performance2)
    end

    context 'when there are TEMPORARY seats without orders' do
      before do
        # Create TEMPORARY seats without orders (orphaned holds)
        @orphaned_seats = performance1.seat_assignments.take(3)
        @orphaned_seats.each do |sa|
          sa.update!(status: SeatAssignment::TEMPORARY, order_uuid: nil, accessibility: 'wheelchair')
        end
      end

      it 'releases the orphaned TEMPORARY seats' do
        count = SeatAssignment.release_temporary_holds_for_performance(performance1.id)

        expect(count).to eq(3)
        @orphaned_seats.each do |sa|
          sa.reload
          expect(sa.status).to eq(SeatAssignment::AVAILABLE)
          expect(sa.order_uuid).to be_nil
          expect(sa.accessibility).to be_nil
        end
      end
    end

    context 'when there are TEMPORARY seats with valid orders in HOLDING_SEAT_STATUSES' do
      before do
        # Create a simple order and manually assign seats
        ticket_class = performance1.ticket_class_allocations.first.ticket_class
        @ticket_order = TicketOrder.new(
          status: Order::HOLD,
          performance: performance1,
          address: FactoryBot.create(:address),
          payment_type: FactoryBot.create(:cash_payment_type)
        )
        @ticket_order.ticket_line_items << FactoryBot.build(:ticket_line_item,
                                                            ticket_class: ticket_class,
                                                            ticket_count: 2,
                                                            order: @ticket_order)

        # Manually assign seats to this order with TEMPORARY status
        @held_seats = performance1.seat_assignments.where(status: SeatAssignment::AVAILABLE).take(2)
        @held_seats.each do |sa|
          sa.update!(status: SeatAssignment::TEMPORARY, order_uuid: @ticket_order.uuid)
          @ticket_order.seats << sa
        end
        @ticket_order.save!

        # Ensure seats remain TEMPORARY (save! might have changed them to ASSIGNED)
        @held_seats.each do |sa|
          sa.reload
          sa.update!(status: SeatAssignment::TEMPORARY) unless sa.status == SeatAssignment::TEMPORARY
        end
      end

      it 'does NOT release seats associated with valid holding orders' do
        count = SeatAssignment.release_temporary_holds_for_performance(performance1.id)

        expect(count).to eq(0)
        @held_seats.each do |sa|
          sa.reload
          expect(sa.status).to eq(SeatAssignment::TEMPORARY)
          expect(sa.order_uuid).to eq(@ticket_order.uuid)
        end
      end
    end

    context 'when there are TEMPORARY seats with orders in non-holding statuses' do
      before do
        # Create a simple order with CANCELED status
        ticket_class = performance1.ticket_class_allocations.first.ticket_class
        @canceled_order = TicketOrder.new(
          status: Order::CANCELED,
          performance: performance1,
          address: FactoryBot.create(:address),
          payment_type: FactoryBot.create(:cash_payment_type)
        )
        @canceled_order.ticket_line_items << FactoryBot.build(:ticket_line_item,
                                                              ticket_class: ticket_class,
                                                              ticket_count: 2,
                                                              order: @canceled_order)

        # Saving an order as CANCELED releases its seats (SeatRelease), so
        # the TEMPORARY holds are left on it afterwards, as a stray pick would.
        @canceled_order.save!
        @abandoned_seats = performance1.seat_assignments.where(status: SeatAssignment::AVAILABLE).take(2)
        @abandoned_seats.each do |sa|
          sa.update!(status: SeatAssignment::TEMPORARY, order_uuid: @canceled_order.uuid)
        end
      end

      it 'releases seats associated with non-holding orders' do
        count = SeatAssignment.release_temporary_holds_for_performance(performance1.id)

        expect(count).to eq(2)
        @abandoned_seats.each do |sa|
          sa.reload
          expect(sa.status).to eq(SeatAssignment::AVAILABLE)
          expect(sa.order_uuid).to be_nil
        end
      end
    end

    context 'when there are ASSIGNED seats' do
      before do
        @assigned_seats = performance1.seat_assignments.take(2)
        @assigned_seats.each do |sa|
          sa.update!(status: SeatAssignment::ASSIGNED, order_uuid: SecureRandom.uuid)
        end
      end

      it 'does NOT release ASSIGNED seats' do
        count = SeatAssignment.release_temporary_holds_for_performance(performance1.id)

        expect(count).to eq(0)
        @assigned_seats.each do |sa|
          sa.reload
          expect(sa.status).to eq(SeatAssignment::ASSIGNED)
          expect(sa.order_uuid).not_to be_nil
        end
      end
    end

    context 'when releasing seats clears order_uuid and accessibility' do
      before do
        @seat_with_accessibility = performance1.seat_assignments.first
        @seat_with_accessibility.update!(
          status: SeatAssignment::TEMPORARY,
          order_uuid: SecureRandom.uuid,
          accessibility: 'wheelchair'
        )
      end

      it 'clears both order_uuid and accessibility fields' do
        SeatAssignment.release_temporary_holds_for_performance(performance1.id)

        @seat_with_accessibility.reload
        expect(@seat_with_accessibility.order_uuid).to be_nil
        expect(@seat_with_accessibility.accessibility).to be_nil
      end
    end

    context 'when scoping to specific performance' do
      before do
        # Create TEMPORARY seats in performance1
        @perf1_seats = performance1.seat_assignments.take(2)
        @perf1_seats.each do |sa|
          sa.update!(status: SeatAssignment::TEMPORARY, order_uuid: nil)
        end

        # Create TEMPORARY seats in performance2
        @perf2_seats = performance2.seat_assignments.take(2)
        @perf2_seats.each do |sa|
          sa.update!(status: SeatAssignment::TEMPORARY, order_uuid: nil)
        end
      end

      it 'only releases seats for the specified performance' do
        count = SeatAssignment.release_temporary_holds_for_performance(performance1.id)

        expect(count).to eq(2)

        # Performance 1 seats should be released
        @perf1_seats.each do |sa|
          sa.reload
          expect(sa.status).to eq(SeatAssignment::AVAILABLE)
        end

        # Performance 2 seats should remain TEMPORARY
        @perf2_seats.each do |sa|
          sa.reload
          expect(sa.status).to eq(SeatAssignment::TEMPORARY)
        end
      end
    end

    context 'when there is a mix of seat types' do
      before do
        seats = performance1.seat_assignments.take(6)

        # 2 orphaned TEMPORARY seats (should be released)
        @orphaned = seats[0..1]
        @orphaned.each do |sa|
          sa.update!(status: SeatAssignment::TEMPORARY, order_uuid: nil)
        end

        # 2 TEMPORARY seats with valid HOLD order (should NOT be released)
        ticket_class = performance1.ticket_class_allocations.first.ticket_class
        @valid_order = TicketOrder.new(
          status: Order::HOLD,
          performance: performance1,
          address: FactoryBot.create(:address),
          payment_type: FactoryBot.create(:cash_payment_type)
        )
        @valid_order.ticket_line_items << FactoryBot.build(:ticket_line_item,
                                                           ticket_class: ticket_class,
                                                           ticket_count: 2,
                                                           order: @valid_order)
        # Assign seats before saving to satisfy validation
        @valid_hold = seats[2..3]
        @valid_hold.each do |sa|
          sa.update!(status: SeatAssignment::TEMPORARY, order_uuid: @valid_order.uuid)
          @valid_order.seats << sa
        end
        @valid_order.save!

        # Ensure seats remain TEMPORARY (save! might have changed them to ASSIGNED)
        @valid_hold.each do |sa|
          sa.reload
          sa.update!(status: SeatAssignment::TEMPORARY) unless sa.status == SeatAssignment::TEMPORARY
        end

        # 2 ASSIGNED seats (should NOT be released)
        @assigned = seats[4..5]
        @assigned.each do |sa|
          sa.update!(status: SeatAssignment::ASSIGNED, order_uuid: SecureRandom.uuid)
        end
      end

      it 'only releases the orphaned TEMPORARY seats' do
        count = SeatAssignment.release_temporary_holds_for_performance(performance1.id)

        expect(count).to eq(2)

        # Orphaned seats should be AVAILABLE
        @orphaned.each do |sa|
          sa.reload
          expect(sa.status).to eq(SeatAssignment::AVAILABLE)
        end

        # Valid hold seats should remain TEMPORARY
        @valid_hold.each do |sa|
          sa.reload
          expect(sa.status).to eq(SeatAssignment::TEMPORARY)
        end

        # Assigned seats should remain ASSIGNED
        @assigned.each do |sa|
          sa.reload
          expect(sa.status).to eq(SeatAssignment::ASSIGNED)
        end
      end
    end

    context 'when there are no seats to release' do
      it 'returns zero' do
        count = SeatAssignment.release_temporary_holds_for_performance(performance1.id)
        expect(count).to eq(0)
      end
    end
  end

  describe '.reseating_commit with non-seat tickets on the order' do
    let(:production) { FactoryBot.create(:production_with_reserved_seating) }
    let(:performance) do
      FactoryBot.create(:reserved_seating, production: production, performance_date: Date.current + 1.day,
                                           performance_time: Time.parse('19:00'))
    end

    before do
      SeatAssignment.available_seat_assignments(performance)
    end

    it 'commits when held seats match the seat-holding ticket count (ignoring non-seat tickets)' do
      seat_class = FactoryBot.create(:ticket_class, production: production)
      addon_class = FactoryBot.create(:ticket_class, production: production, holds_seats: false)
      [seat_class, addon_class].each do |tc|
        tca = performance.ticket_class_allocations.find_or_initialize_by(ticket_class: tc)
        tca.available = true
        tca.save!
      end

      order = TicketOrder.new(
        status: Order::HOLD,
        performance: performance,
        address: FactoryBot.create(:address),
        payment_type: FactoryBot.create(:cash_payment_type)
      )
      seat = performance.seat_assignments.reload.find { |a| a.status == SeatAssignment::AVAILABLE }
      seat.update!(order_uuid: order.uuid, ticket_class_id: seat_class.id, status: SeatAssignment::ASSIGNED)
      order.seats << seat
      order.ticket_line_items << FactoryBot.build(:ticket_line_item, ticket_class: seat_class,
                                                                     ticket_count: 1, seat_assignment_id: seat.id, order: order)
      order.ticket_line_items << FactoryBot.build(:ticket_line_item, ticket_class: addon_class,
                                                                     ticket_count: 1, order: order)
      order.save!

      # Reseat in progress: the original seat is releasing, a new one is held.
      seat.update!(status: SeatAssignment::RELEASING)
      target = performance.seat_assignments.reload.find { |a| a.status == SeatAssignment::AVAILABLE }
      target.update!(order_uuid: order.uuid, ticket_class_id: seat_class.id,
                     status: SeatAssignment::TEMPORARY)

      # number_of_tickets is 2 but only 1 seat is held — the commit must
      # compare against number_of_seats (1) and succeed.
      expect(SeatAssignment.reseating_commit(order.uuid)).to eq('success')
      expect(target.reload.status).to eq(SeatAssignment::ASSIGNED)
      expect(seat.reload.status).to eq(SeatAssignment::AVAILABLE)
    end
  end

  describe '.reseating_zone_conflict' do
    let(:production) { FactoryBot.create(:production_with_reserved_seating) }
    let(:performance) do
      FactoryBot.create(:reserved_seating, production: production, performance_date: Date.current + 1.day,
                                           performance_time: Time.parse('19:00'))
    end
    let(:order_uuid) { SecureRandom.uuid }

    before do
      SeatAssignment.available_seat_assignments(performance)
    end

    def make_releasing(zone_id:)
      ticket_class = FactoryBot.create(:ticket_class, production: production, zone_id: zone_id)
      sa = performance.seat_assignments.reload.find { |a| a.status == SeatAssignment::AVAILABLE }
      sa.update!(order_uuid: order_uuid, ticket_class_id: ticket_class.id,
                 status: SeatAssignment::RELEASING)
      sa
    end

    def make_incoming(seat_zone:)
      sa = performance.seat_assignments.reload.find { |a| a.status == SeatAssignment::AVAILABLE }
      sa.seat.update!(zone: seat_zone)
      sa.update!(order_uuid: order_uuid, status: SeatAssignment::TEMPORARY)
      sa
    end

    it 'is nil when nothing is releasing (not a reseat)' do
      expect(SeatAssignment.reseating_zone_conflict(order_uuid)).to be_nil
    end

    it 'is nil when the releasing class is a wildcard' do
      make_releasing(zone_id: '*')
      make_incoming(seat_zone: 'Q9')
      expect(SeatAssignment.reseating_zone_conflict(order_uuid)).to be_nil
    end

    it 'reports a conflict when a specific-zone class has no seat in its zone' do
      make_releasing(zone_id: 'A')
      make_incoming(seat_zone: 'B')
      conflict = SeatAssignment.reseating_zone_conflict(order_uuid)
      expect(conflict).to include('zone A')
    end

    it 'is nil when every specific-zone class is covered by a matching seat' do
      make_releasing(zone_id: 'A')
      make_releasing(zone_id: 'A')
      make_incoming(seat_zone: 'A')
      make_incoming(seat_zone: 'A')
      expect(SeatAssignment.reseating_zone_conflict(order_uuid)).to be_nil
    end

    it 'lets wildcards absorb leftover seats after specific zones are satisfied' do
      make_releasing(zone_id: 'A')
      make_releasing(zone_id: '*')
      make_incoming(seat_zone: 'A')
      make_incoming(seat_zone: 'B')
      expect(SeatAssignment.reseating_zone_conflict(order_uuid)).to be_nil
    end
  end

  describe '.release_expired_temporary_holds' do
    let(:production) { FactoryBot.create(:production_with_reserved_seating) }
    let(:performance) do
      FactoryBot.create(:reserved_seating, production: production, performance_date: Date.current + 1.day,
                                           performance_time: Time.parse('19:00'))
    end
    let(:seat_class) { FactoryBot.create(:ticket_class, production: production) }
    let(:expired_at) do
      Time.current - (Rails.configuration.x.server_config['order_expiration_in_minutes'].to_i + 1).minutes
    end

    before { SeatAssignment.available_seat_assignments(performance) }

    def order_with_status(status)
      order = TicketOrder.new(status: Order::NEW, performance: performance,
                              address: FactoryBot.create(:address),
                              payment_type: FactoryBot.create(:cash_payment_type))
      order.save!
      order.update_column(:status, status)
      order
    end

    def expired_hold_for(order)
      sa = performance.seat_assignments.reload.find { |a| a.status == SeatAssignment::AVAILABLE }
      sa.update_columns(order_uuid: order.uuid, ticket_class_id: seat_class.id,
                        status: SeatAssignment::TEMPORARY, updated_at: expired_at)
      sa
    end

    it 'releases an abandoned Add to Order pick on a settled order' do
      sa = expired_hold_for(order_with_status(Order::PROCESSED))

      SeatAssignment.release_expired_temporary_holds

      expect(sa.reload.status).to eq(SeatAssignment::AVAILABLE)
      expect(sa.order_uuid).to be_nil
    end

    it 'keeps a settled order hold that already has a line item' do
      order = order_with_status(Order::PROCESSED)
      sa = expired_hold_for(order)
      TicketLineItem.create!(order_id: order.id, ticket_class: seat_class, ticket_count: 1, seat_assignment_id: sa.id)

      SeatAssignment.release_expired_temporary_holds

      expect(sa.reload.status).to eq(SeatAssignment::TEMPORARY)
    end

    it 'keeps an expired hold that belongs to an unsettled saved order' do
      sa = expired_hold_for(order_with_status(Order::HOLD))

      SeatAssignment.release_expired_temporary_holds

      expect(sa.reload.status).to eq(SeatAssignment::TEMPORARY)
    end
  end
end
