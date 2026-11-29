require 'rails_helper'
require Rails.root.join('spec/support/overflow_hold_fixtures')

RSpec.describe NotificationMailer, type: :mailer do
  include OverflowHoldFixtures

  describe '#wheelchair_conversion_alert' do
    before { allow(Resque).to receive(:enqueue) }

    let(:recipient) { 'boxoffice@example.com' }

    def body_of(order)
      CGI.unescapeHTML(described_class.wheelchair_conversion_alert(order, recipient).body.encoded)
    end

    context 'with reserved seating' do
      let(:performance) { block_performance }
      let(:seats) { block_seats(performance) }

      def location(key)
        seats[key].seat.location
      end

      it 'names the wheelchair seat and the overflow seat held for it' do
        order = seated_order(performance, seats[:w1a], seats[:p1], wheelchair: [seats[:w1a]])
        OverflowHold.sync(performance.id)

        body = body_of(order)

        expect(body).to include("Remaining in wheelchair at: #{location(:w1a)}",
                                "Held automatically: #{location(:o1)}",
                                'No overflow seat needs reseating.')
        expect(body).not_to include('Needs action')
        expect(body).not_to include('Please make sure any appropriate holds are maintained.', 'Transferring from wheelchair at:')
      end

      it 'lists a transfer-only order without held seats or actions' do
        seated_order(performance, seats[:o1])
        order = seated_order(performance, seats[:w1a], seats[:w1b], transfer: [seats[:w1a], seats[:w1b]])
        OverflowHold.sync(performance.id)
        expected = [location(:w1a), location(:w1b)].sort.join(', ')

        body = body_of(order)

        expect(body).to include('has requested wheelchair seating', "Transferring from wheelchair at: #{expected}")
        expect(body).not_to include('Remaining in wheelchair at:', 'Held automatically:', 'Needs action',
                                    'already booked')
      end

      it 'lists both kinds for an order with a remain seat and a transfer seat' do
        order = seated_order(performance, seats[:w1a], seats[:w2], wheelchair: [seats[:w1a]], transfer: [seats[:w2]])
        OverflowHold.sync(performance.id)

        body = body_of(order)

        expect(body).to include("Remaining in wheelchair at: #{location(:w1a)}",
                                "Transferring from wheelchair at: #{location(:w2)}",
                                "Held automatically: #{location(:o1)}")
        expect(body).not_to include(location(:o2))
      end

      it 'names the neighbour held instead when a patron is booked on the overflow seat' do
        label_block!(seats)
        seated_order(performance, seats[:o1])
        order = seated_order(performance, seats[:w1a], wheelchair: [seats[:w1a]])
        OverflowHold.sync(performance.id)

        body = body_of(order)

        expect(body).to include("Each overflow seat in the wheelchair seat's block gives up a seat, held",
                                'or a nearby seat when a patron has it.',
                                'Held automatically: A-08', 'No overflow seat needs reseating.')
        expect(body).not_to include('Needs action', 'already booked')
      end

      it 'asks staff to reseat the patron booked on the overflow seat when the block has no free seat' do
        other = seated_order(performance, seats[:o1], seats[:w1b], seats[:r1])
        order = seated_order(performance, seats[:w1a], wheelchair: [seats[:w1a]])
        OverflowHold.sync(performance.id)

        body = body_of(order)

        expect(body).to include('Needs action',
                                "Overflow seat #{location(:o1)} is already booked on order ##{other.id}. " \
                                'Reseat that patron.')
        expect(body).not_to include('No overflow seat needs reseating.', 'Held automatically:')
      end

      it 'names the neighbour held instead when the wheelchair is in the overflow seat' do
        label_block!(seats)
        order = seated_order(performance, seats[:o1], wheelchair: [seats[:o1]])
        OverflowHold.sync(performance.id)

        body = body_of(order)

        expect(body).to include('Remaining in wheelchair at: A-09', 'Held automatically: A-08',
                                'No overflow seat needs reseating.')
        expect(body).not_to include('Needs action')
      end

      it 'holds a neighbour, with nothing to reseat, while the overflow seat is in another patron cart' do
        label_block!(seats)
        book!(seats[:o1], status: SeatAssignment::TEMPORARY, wheelchair: false)
        order = seated_order(performance, seats[:w1a], wheelchair: [seats[:w1a]])
        OverflowHold.sync(performance.id)

        body = body_of(order)

        expect(body).to include('Held automatically: A-08', 'No overflow seat needs reseating.')
        expect(body).not_to include('Needs action', "another patron's cart")
      end

      it 'says when the overflow seat is in another patron cart and the block has no free seat' do
        book!(seats[:o1], status: SeatAssignment::TEMPORARY, wheelchair: false)
        book!(seats[:w1b], wheelchair: false)
        book!(seats[:r1], wheelchair: false)
        order = seated_order(performance, seats[:w1a], wheelchair: [seats[:w1a]])
        OverflowHold.sync(performance.id)

        body = body_of(order)

        expect(body).to include('Needs action', "Overflow seat #{location(:o1)} is in another patron's cart")
      end

      it 'says the overflow seat is being picked when a saved order holds it as Held and the block has no free seat' do
        picking = bare_order(performance)
        book!(seats[:o1], status: SeatAssignment::TEMPORARY, wheelchair: false, order: picking)
        book!(seats[:w1b], wheelchair: false)
        book!(seats[:r1], wheelchair: false)
        order = seated_order(performance, seats[:w1a], wheelchair: [seats[:w1a]])
        OverflowHold.sync(performance.id)

        body = body_of(order)

        expect(body).to include("Overflow seat #{location(:o1)} is being picked on order ##{picking.id}")
        expect(body).not_to include('already booked')
      end
    end

    context 'with general admission' do
      it 'keeps the plain request and lists no overflow seats' do
        order = FactoryBot.create(:ticket_order, :for_a_single_ticket, :general_admission)

        body = body_of(order)

        expect(body).to include('has requested wheelchair seating',
                                'Please make sure any appropriate holds are maintained.')
        expect(body).not_to include('Remaining in wheelchair at:', 'Transferring from wheelchair at:', 'Held automatically:', 'Needs action',
                                    'Overflow seat', 'No overflow seat needs reseating.')
      end
    end
  end
end
