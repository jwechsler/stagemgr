require 'rails_helper'

RSpec.describe DigitalTicketable do
  let(:email_message) { 'A digital ticket needs an email address to send it to.' }

  let(:performance) { FactoryBot.create(:performance) }
  let(:production) { performance.production }
  let(:venue) { production.venue }

  def offer_digital_tickets(at_venue = venue)
    FactoryBot.create(:visit_block, :digital_ticket, location: at_venue.location, venues: [at_venue])
  end

  def in_person_class
    performance.ticket_class_allocations.map(&:ticket_class).find(&:admission_in_person?)
  end

  def extra_class(code, **attrs)
    ticket_class = FactoryBot.create(:ticket_class, { production: production, class_code: code }.merge(attrs))
    FactoryBot.create(:ticket_class_allocation, performance: performance, ticket_class: ticket_class,
                                                ticket_limit: 10)
    ticket_class
  end

  def unsaved_order(ticket_class: in_person_class, count: 1, **attrs)
    order = FactoryBot.build(:ticket_order, { performance: performance }.merge(attrs))
    order.ticket_line_items.build(ticket_class: ticket_class, ticket_count: count)
    order
  end

  def paid_digital_order
    order = FactoryBot.create(:ticket_order, :for_a_pair_of_tickets, :paid_with_cash)
    offer_digital_tickets(order.performance.production.venue)
    order.update!(digital_ticket: true)
    order
  end

  describe '#digital_ticket_available?' do
    it 'is false when the venue has no digital ticket visit block' do
      expect(unsaved_order.digital_ticket_available?).to be false
    end

    it 'is true when the venue offers digital tickets and someone attends in person' do
      offer_digital_tickets

      expect(unsaved_order.digital_ticket_available?).to be true
    end

    it 'works on an order that has not been saved' do
      offer_digital_tickets
      order = unsaved_order

      expect(order).to be_new_record
      expect(order.digital_ticket_available?).to be true
    end

    it 'is false for an order holding only virtual tickets' do
      offer_digital_tickets
      stream = extra_class('DTSTRM', admission: 'virtual', holds_seats: false)

      expect(unsaved_order(ticket_class: stream).digital_ticket_available?).to be false
    end

    context 'when a line item ticket class is Physical Only' do
      let(:pickup_class) { extra_class('DTPICK', admission: 'physical_only') }
      let(:order) do
        unsaved_order.tap { |o| o.ticket_line_items.build(ticket_class: pickup_class, ticket_count: 1) }
      end

      before { offer_digital_tickets }

      it 'is false' do
        expect(order.digital_ticket_available?).to be false
      end

      it 'is true again when that line item has a zero count' do
        order.ticket_line_items.last.ticket_count = 0

        expect(order.digital_ticket_available?).to be true
      end

      it 'is true again when that line item is marked for destruction' do
        order.ticket_line_items.last.mark_for_destruction

        expect(order.digital_ticket_available?).to be true
      end
    end
  end

  describe '#pickup_only_ticket_classes' do
    it 'lists each pickup-only class once' do
      first_pickup = extra_class('DTPK1', admission: 'physical_only')
      second_pickup = extra_class('DTPK2', admission: 'physical_only')
      order = unsaved_order
      order.ticket_line_items.build(ticket_class: first_pickup, ticket_count: 1)
      order.ticket_line_items.build(ticket_class: first_pickup, ticket_count: 2)
      order.ticket_line_items.build(ticket_class: second_pickup, ticket_count: 1)

      expect(order.pickup_only_ticket_classes).to contain_exactly(first_pickup, second_pickup)
    end

    it 'is empty when no class is Physical Only' do
      expect(unsaved_order.pickup_only_ticket_classes).to be_empty
    end
  end

  describe 'normalisation on save' do
    it 'stores false when digital tickets are not available' do
      order = unsaved_order(digital_ticket: true)

      order.save!

      expect(order.reload.digital_ticket).to be false
    end

    it 'keeps true when digital tickets are available' do
      offer_digital_tickets
      order = unsaved_order(digital_ticket: true)

      order.save!

      expect(order.reload.digital_ticket).to be true
    end

    context 'when the order was already saved' do
      let!(:block) { offer_digital_tickets }

      def saved_digital_order
        unsaved_order(digital_ticket: true).tap(&:save!)
      end

      it 'keeps digital and its token after the venue block is destroyed' do
        order = saved_digital_order
        token = order.ticket_token
        block.destroy!

        order.save!

        expect(order.reload.digital_ticket).to be true
        expect(order.ticket_token).to eq(token)
      end

      it 'keeps digital and its token after the block is narrowed to another venue' do
        order = saved_digital_order
        token = order.ticket_token
        other_venue = FactoryBot.create(:venue, location: venue.location)
        block.update!(venues: [other_venue])

        order.save!

        expect(order.reload.digital_ticket).to be true
        expect(order.ticket_token).to eq(token)
      end

      it 'leaves a pickup order as pickup when switched to digital at a venue without a block' do
        order = unsaved_order(digital_ticket: false).tap(&:save!)
        block.destroy!

        order.digital_ticket = true
        order.save!

        expect(order.reload.digital_ticket).to be false
      end

      it 'becomes pickup when moved to a performance at a venue without digital tickets' do
        order = saved_digital_order
        other_venue = FactoryBot.create(:venue, location: FactoryBot.create(:location, name: 'Annex'))
        other_performance = FactoryBot.create(:performance,
                                              production: FactoryBot.create(:production, venue: other_venue))
        other_class = other_performance.ticket_class_allocations.map(&:ticket_class).find(&:admission_in_person?)

        order.performance = other_performance
        order.ticket_line_items.each { |li| li.ticket_class = other_class }
        order.save!

        expect(order.reload.digital_ticket).to be false
      end

      it 'becomes pickup when it gains a pickup-only ticket class, block still present' do
        order = saved_digital_order
        pickup_class = extra_class('DTPICK2', admission: 'physical_only')
        order.performance.reload
        order.ticket_line_items.build(ticket_class: pickup_class, ticket_count: 1)

        order.save!

        expect(order.reload.digital_ticket).to be false
      end
    end
  end

  describe 'email validation' do
    before { offer_digital_tickets }

    [Order::HOLD, Order::PROCESSING, Order::PROCESSED].each do |status|
      it "rejects a #{status} digital order with a placeholder address" do
        order = unsaved_order(digital_ticket: true, status: status,
                              address: FactoryBot.build(:address, placeholder: true))

        order.valid?

        expect(order.errors[:base]).to include(email_message)
      end

      it "rejects a #{status} digital order whose address has no email" do
        order = unsaved_order(digital_ticket: true, status: status, address: FactoryBot.build(:address, email: nil))

        order.valid?

        expect(order.errors[:base]).to include(email_message)
      end
    end

    it 'accepts a held digital order with a real email' do
      order = unsaved_order(digital_ticket: true, status: Order::HOLD)

      order.valid?

      expect(order.errors[:base]).not_to include(email_message)
    end

    it 'does not check a New order' do
      order = unsaved_order(digital_ticket: true, status: Order::NEW,
                            address: FactoryBot.build(:address, placeholder: true))

      order.valid?

      expect(order.errors[:base]).not_to include(email_message)
    end

    it 'never checks a pickup order' do
      order = unsaved_order(digital_ticket: false, status: Order::HOLD,
                            address: FactoryBot.build(:address, placeholder: true))

      order.valid?

      expect(order.errors[:base]).not_to include(email_message)
    end

    it 'does not re-check a Processed digital order when an unrelated attribute changes' do
      order = unsaved_order(digital_ticket: true, status: Order::PROCESSED)
      order.save!
      order.address.update_column(:placeholder, true)
      order.reload

      order.notes = 'Patron called about parking'
      order.valid?

      expect(order.digital_ticket).to be true
      expect(order.errors[:base]).not_to include(email_message)
    end
  end

  describe 'ticket token' do
    before { offer_digital_tickets }

    it 'is issued on the first save as digital: 32 URL-safe characters' do
      order = unsaved_order(digital_ticket: true)

      order.save!

      expect(order.reload.ticket_token).to match(/\A[A-Za-z0-9_-]{32}\z/)
    end

    it 'is nil for a pickup order' do
      order = unsaved_order(digital_ticket: false)

      order.save!

      expect(order.reload.ticket_token).to be_nil
    end

    it 'is unchanged by later saves' do
      order = unsaved_order(digital_ticket: true)
      order.save!
      token = order.ticket_token

      order.update!(notes: 'Second save')

      expect(order.reload.ticket_token).to eq(token)
    end

    it 'is kept when the order is switched to pickup' do
      order = unsaved_order(digital_ticket: true)
      order.save!
      token = order.ticket_token

      order.update!(digital_ticket: false)

      expect(order.reload.ticket_token).to eq(token)
      expect(order.digital_ticket).to be false
    end

    it 'differs between two orders' do
      first = unsaved_order(digital_ticket: true).tap(&:save!)
      second = unsaved_order(digital_ticket: true).tap(&:save!)

      expect(first.ticket_token).not_to eq(second.ticket_token)
    end
  end

  describe 'splitting a digital order' do
    it 'gives each split copy its own token and leaves the original its own' do
      original = paid_digital_order
      original_token = original.ticket_token
      expect(original_token).to be_present

      split_one, split_two = original.split([original.flatten_ticket_line_items[0]])

      expect(original.reload.ticket_token).to eq(original_token)
      [split_one, split_two].each do |copy|
        expect(copy.reload.ticket_token).to be_present
        expect(copy.ticket_token).not_to eq(original_token)
      end
      expect(split_one.ticket_token).not_to eq(split_two.ticket_token)
    end
  end

  describe '#stamp_fulfillment and #fulfillment_method' do
    let(:order) { unsaved_order }

    it 'stamps the method and time without saving' do
      at = Time.current.change(usec: 0)

      order.stamp_fulfillment(DigitalTicketable::FULFILLED_VIA_DIGITAL, at: at)

      expect(order.fulfilled_via).to eq('digital')
      expect(order.fulfilled_at).to eq(at)
      expect(order).to be_new_record
    end

    it 'defaults the time to now' do
      order.stamp_fulfillment(DigitalTicketable::FULFILLED_VIA_PAPER)

      expect(order.fulfilled_at).to be_present
    end

    it 'is :digital when stamped digital' do
      order.status = Order::FULFILLED
      order.stamp_fulfillment(DigitalTicketable::FULFILLED_VIA_DIGITAL)

      expect(order.fulfillment_method).to eq(:digital)
    end

    it 'is :paper when Fulfilled and stamped paper' do
      order.status = Order::FULFILLED
      order.stamp_fulfillment(DigitalTicketable::FULFILLED_VIA_PAPER)

      expect(order.fulfillment_method).to eq(:paper)
    end

    it 'is nil for a Fulfilled order with no method, even with printable tickets' do
      order.status = Order::FULFILLED

      expect(order.contains_printable_tickets?).to be true
      expect(order.fulfilled_via).to be_blank
      expect(order.fulfillment_method).to be_nil
    end

    it 'is nil for a Processed order with no method' do
      order.status = Order::PROCESSED

      expect(order.fulfillment_method).to be_nil
    end

    it 'reports the stamped channel whatever the status' do
      order.status = Order::PROCESSED
      order.stamp_fulfillment(DigitalTicketable::FULFILLED_VIA_PAPER)

      expect(order.fulfillment_method).to eq(:paper)
    end

    it 'keeps reporting the channel of an Unclaimed order' do
      order.status = Order::UNCLAIMED
      order.fulfilled_via = DigitalTicketable::FULFILLED_VIA_DIGITAL

      expect(order.fulfillment_method).to eq(:digital)
    end
  end

  describe '#fulfill_without_printing!' do
    let(:followup_performance) do
      performance = FactoryBot.create(:general_admission, performance_date: Date.current + 7.days)
      # The schema default production_class is outside PRODUCTION_CLASSES and
      # would turn off ticket email templates, and with them the follow-up.
      performance.production.update!(production_class: Production::PRIMETIME)
      performance
    end
    let(:order) do
      FactoryBot.create(:ticket_order, :for_a_pair_of_tickets, :paid_with_cash, performance: followup_performance)
    end

    it 'saves a processed order as fulfilled with a time and no method' do
      expect(order.status).to eq(Order::PROCESSED)

      order.fulfill_without_printing!

      order.reload
      expect(order.status).to eq(Order::FULFILLED)
      expect(order.fulfilled_via).to be_nil
      expect(order.fulfilled_at).to be_present
      expect(order.fulfillment_method).to be_nil
    end

    it 'creates the performance follow-up task' do
      order.fulfill_without_printing!

      followups = OutreachTask.where(order_id: order.id).select { |t| t.method_symbol&.include?('followup') }
      expect(followups.count).to eq(1)
      expect(followups.first.execute_at.to_date).to eq(followup_performance.performance_date.end_of_week + 1.day)
    end

    it 'queues no print job' do
      allow(Resque).to receive(:enqueue)
      allow(PrintingService).to receive(:new)

      order.fulfill_without_printing!

      expect(Resque).not_to have_received(:enqueue).with(PrintBatchJob, any_args)
      expect(PrintingService).not_to have_received(:new)
    end
  end

  describe 'Fulfilled to Unclaimed' do
    it 'clears the fulfillment time but keeps the channel' do
      order = FactoryBot.create(:ticket_order, :for_a_pair_of_tickets, :paid_with_cash)
      order.status = Order::FULFILLED
      order.stamp_fulfillment(DigitalTicketable::FULFILLED_VIA_PAPER)
      order.save!

      order.transition_to!(Order::UNCLAIMED)

      order.reload
      expect(order.status).to eq(Order::UNCLAIMED)
      expect(order.fulfilled_via).to eq('paper')
      expect(order.fulfilled_at).to be_nil
      expect(order.fulfillment_method).to eq(:paper)
    end
  end

  describe '#switch_to_pickup!' do
    it 'saves the order as pickup and keeps its token' do
      order = paid_digital_order
      token = order.ticket_token

      order.switch_to_pickup!

      order.reload
      expect(order.digital_ticket).to be false
      expect(order.ticket_token).to eq(token)
      expect(order.status).to eq(Order::PROCESSED)
    end
  end

  describe '#digital_ticket_choice_shown?' do
    it 'is true for a digital order' do
      offer_digital_tickets

      expect(unsaved_order(digital_ticket: true).digital_ticket_choice_shown?).to be true
    end

    it 'is true for a pickup order at a venue offering digital tickets' do
      offer_digital_tickets

      expect(unsaved_order(digital_ticket: false).digital_ticket_choice_shown?).to be true
    end

    it 'is false for a pickup order at a venue without digital tickets' do
      expect(unsaved_order(digital_ticket: false).digital_ticket_choice_shown?).to be false
    end

    it 'is false for a virtual-only order at a venue offering digital tickets' do
      offer_digital_tickets
      stream = extra_class('DTSTRM4', admission: 'virtual', holds_seats: false)

      expect(unsaved_order(ticket_class: stream).digital_ticket_choice_shown?).to be false
    end
  end

  describe '#digital_ticket_choice_editable?' do
    before { offer_digital_tickets }

    { Order::HOLD => true, Order::PROCESSED => true, Order::UNCLAIMED => true,
      Order::NEW => false, Order::FULFILLED => false, Order::REFUNDED => false }.each do |status, expected|
      it "is #{expected} for a #{status} order whose choice is shown" do
        expect(unsaved_order(status: status).digital_ticket_choice_editable?).to be expected
      end
    end

    it 'is false for a Processed order whose choice is not shown' do
      stream = extra_class('DTSTRM5', admission: 'virtual', holds_seats: false)

      expect(unsaved_order(ticket_class: stream, status: Order::PROCESSED).digital_ticket_choice_editable?).to be false
    end
  end

  describe '#digital_ticket_without_email?' do
    before { offer_digital_tickets }

    it 'is true for a digital order whose address has no email' do
      order = unsaved_order(digital_ticket: true, address: FactoryBot.build(:address, email: nil))

      expect(order.digital_ticket_without_email?).to be true
    end

    it 'is true for a digital order with a placeholder address' do
      order = unsaved_order(digital_ticket: true, address: FactoryBot.build(:address, placeholder: true))

      expect(order.digital_ticket_without_email?).to be true
    end

    it 'is false for a digital order with a real email' do
      order = unsaved_order(digital_ticket: true, address: FactoryBot.build(:address, email: 'patron@example.com'))

      expect(order.digital_ticket_without_email?).to be false
    end

    it 'is false when a pickup-only class means the order cannot be digital' do
      pickup_class = extra_class('DTPICK3', admission: 'physical_only')
      order = unsaved_order(ticket_class: pickup_class, digital_ticket: true,
                            address: FactoryBot.build(:address, email: nil))

      expect(order.digital_ticket_without_email?).to be false
    end

    it 'is false for a pickup order' do
      order = unsaved_order(digital_ticket: false, address: FactoryBot.build(:address, email: nil))

      expect(order.digital_ticket_without_email?).to be false
    end
  end

  describe '#can_issue_digital_ticket?' do
    def emailed_address(email: 'patron@example.com', **attrs)
      FactoryBot.build(:address, { email: email }.merge(attrs))
    end

    def pickup_order(status: Order::PROCESSED, address: emailed_address, **attrs)
      unsaved_order(digital_ticket: false, status: status, address: address, **attrs)
    end

    context 'when the venue offers digital tickets' do
      before { offer_digital_tickets }

      { Order::HOLD => true, Order::PROCESSED => true, Order::UNCLAIMED => true,
        Order::NEW => false, Order::FULFILLED => false, Order::REFUNDED => false }.each do |status, expected|
        it "is #{expected} for a #{status} pickup order with a real email" do
          expect(pickup_order(status: status).can_issue_digital_ticket?).to be expected
        end
      end

      it 'is false for an order that is already digital' do
        order = unsaved_order(digital_ticket: true, status: Order::PROCESSED, address: emailed_address)

        expect(order.can_issue_digital_ticket?).to be false
      end

      it 'is false when a ticket class is Physical Only' do
        pickup_class = extra_class('DTPICK6', admission: 'physical_only')

        expect(pickup_order(ticket_class: pickup_class).can_issue_digital_ticket?).to be false
      end

      it 'is false when the address has no email' do
        expect(pickup_order(address: emailed_address(email: nil)).can_issue_digital_ticket?).to be false
      end

      it 'is false when the address email is not an address' do
        expect(pickup_order(address: emailed_address(email: 'none')).can_issue_digital_ticket?).to be false
      end

      it 'is false for a placeholder address' do
        expect(pickup_order(address: emailed_address(placeholder: true)).can_issue_digital_ticket?).to be false
      end

      it 'is false when the order has no address' do
        order = pickup_order
        order.address = nil

        expect(order.can_issue_digital_ticket?).to be false
      end
    end

    it 'is false at a venue without digital tickets' do
      expect(pickup_order.can_issue_digital_ticket?).to be false
    end
  end

  describe '#can_issue_paper_ticket?' do
    before { offer_digital_tickets }

    { Order::HOLD => true, Order::PROCESSED => true, Order::UNCLAIMED => true,
      Order::NEW => false, Order::FULFILLED => false, Order::REFUNDED => false }.each do |status, expected|
      it "is #{expected} for a #{status} digital order" do
        expect(unsaved_order(digital_ticket: true, status: status).can_issue_paper_ticket?).to be expected
      end
    end

    it 'is false for a pickup order' do
      expect(unsaved_order(digital_ticket: false, status: Order::PROCESSED).can_issue_paper_ticket?).to be false
    end

    it 'is true for a digital order without an email address' do
      order = unsaved_order(digital_ticket: true, status: Order::PROCESSED,
                            address: FactoryBot.build(:address, email: nil))

      expect(order.can_issue_paper_ticket?).to be true
    end
  end

  describe '#door_seating' do
    it 'lists the sorted seat labels of a reserved-seating order' do
      order = FactoryBot.create(:ticket_order, :reserved_seating, :for_a_pair_of_tickets, :paid_with_cash)
      labels = SeatAssignment.where(order_uuid: order.uuid).includes(:seat).map { |sa| sa.seat.location }

      result = order.reload.door_seating

      expect(labels.size).to eq(2)
      expect(result).to eq(seating: 'reserved', seats: labels.sort)
    end

    it 'counts the in-person seat-holding tickets of a general admission order' do
      stream = extra_class('DTSTRM3', admission: 'virtual', holds_seats: false)
      order = unsaved_order(count: 2)
      order.ticket_line_items.build(ticket_class: stream, ticket_count: 3)

      expect(order.door_seating).to eq(seating: 'general', ticket_count: 2)
    end
  end

  describe '#door_status' do
    before { offer_digital_tickets }

    def order_in(status, digital: true)
      unsaved_order(digital_ticket: digital, status: status)
    end

    it 'is :ready for a Processed digital order' do
      expect(order_in(Order::PROCESSED).door_status).to eq(:ready)
    end

    it 'is :used for a Fulfilled order' do
      expect(order_in(Order::FULFILLED).door_status).to eq(:used)
    end

    it 'is :see_box_office for a Processed pickup order' do
      expect(order_in(Order::PROCESSED, digital: false).door_status).to eq(:see_box_office)
    end

    [Order::HOLD, Order::UNCLAIMED].each do |status|
      it "is :see_box_office for a #{status} digital order" do
        expect(order_in(status).door_status).to eq(:see_box_office)
      end
    end

    [Order::REFUNDED, Order::CANCELED, Order::EXCHANGED].each do |status|
      it "is :not_valid for a #{status} order" do
        expect(order_in(status).door_status).to eq(:not_valid)
      end
    end
  end

  describe '#door_holder_name' do
    it 'is the name the order is held under' do
      order = unsaved_order(hold_under: 'Held Name')

      expect(order.door_holder_name).to eq('Held Name')
    end

    it "falls back to the patron's full name" do
      address = FactoryBot.create(:address)
      order = unsaved_order(hold_under: '', address: address)

      expect(address.full_name).to be_present
      expect(order.door_holder_name).to eq(address.full_name)
    end
  end

  describe '#ticket_scans' do
    it "keeps an order's scans when the order is deleted, without the order" do
      order = FactoryBot.create(:ticket_order, performance: performance)
      ticket_scan = FactoryBot.create(:ticket_scan, order: order, result: TicketScan::NOT_VALID)
      expect(order.ticket_scans).to eq([ticket_scan])

      TicketOrder.where(id: order.id).delete_all

      expect(TicketScan.where(id: ticket_scan.id)).to exist
      expect(ticket_scan.reload.order_id).to be_nil
    end
  end
end
