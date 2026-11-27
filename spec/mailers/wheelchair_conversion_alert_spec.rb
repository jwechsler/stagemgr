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

        expect(body).to include("Wheelchair requested at: #{location(:w1a)}",
                                "Held automatically: #{location(:o1)}",
                                'No overflow seat needs reseating.')
        expect(body).not_to include('Needs action')
        expect(body).not_to include('Please make sure any appropriate holds are maintained.')
      end

      it 'asks staff to reseat the patron booked on the overflow seat' do
        other = seated_order(performance, seats[:o1])
        order = seated_order(performance, seats[:w1a], wheelchair: [seats[:w1a]])
        OverflowHold.sync(performance.id)

        body = body_of(order)

        expect(body).to include('Needs action',
                                "Overflow seat #{location(:o1)} is already booked on order ##{other.id}. " \
                                'Reseat that patron.')
        expect(body).not_to include('No overflow seat needs reseating.', 'Held automatically:')
      end

      it 'says when the overflow seat is in another patron cart' do
        book!(seats[:o1], status: SeatAssignment::TEMPORARY, wheelchair: false)
        order = seated_order(performance, seats[:w1a], wheelchair: [seats[:w1a]])
        OverflowHold.sync(performance.id)

        body = body_of(order)

        expect(body).to include('Needs action', "Overflow seat #{location(:o1)} is in another patron's cart")
      end

      it 'says the overflow seat is being picked when a saved order holds it as Held' do
        picking = bare_order(performance)
        book!(seats[:o1], status: SeatAssignment::TEMPORARY, wheelchair: false, order: picking)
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

        expect(body).to include('has requested a wheelchair conversion',
                                'Please make sure any appropriate holds are maintained.')
        expect(body).not_to include('Wheelchair requested at:', 'Held automatically:', 'Needs action',
                                    'Overflow seat', 'No overflow seat needs reseating.')
      end
    end
  end
end
