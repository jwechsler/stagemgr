require 'rails_helper'
require Rails.root.join('spec/support/authorization_matrix')

# What a theater user does with orders for their own theater: place one, work
# on one that is held, and read, annotate and resend one that is settled.
# Order entry takes ids from the form (ticket class, seat, order uuid, status);
# the examples at the end say what each does when it is not the user's own.
RSpec.describe "Theater user and their own theater's orders", :authz, type: :request do
  include RequestLogin
  include AuthorizationMatrix::RequestHelpers

  before(:all) { @world = AuthorizationMatrix::World.build }
  after(:all) { DatabaseCleaner.clean_with(:deletion) }

  let(:world) { @world }
  let(:own_class) { world.ticket_class_a }
  let(:cash) { world.ticket_order_a.payment_type }
  let(:own_line) { { ticket_class_id: own_class.id, ticket_class_code: own_class.class_code, ticket_count: 1 } }

  before { allow(Resque).to receive(:enqueue) }

  def as(persona)
    log_in(world.user(persona))
    raise "could not log in as #{persona}" unless response.redirect?
  end

  def ask(verb, path, **)
    get '/login'
    matrix_request(verb, path, **)
  end

  # Posts the order entry form for theater A's performance.
  def enter_order(line: own_line, action: 'Place Order', uuid: SecureRandom.uuid, order: {})
    ask(:post, '/admin/ticket_orders', params: {
          submit_action: action, uuid: uuid, production_id: world.production_a.id,
          ticket_order: { performance_code: world.performance_a.performance_code, payment_type_id: cash.id,
                          address_attributes: { full_name: 'Entered Patron', email: 'entered@example.com' },
                          ticket_line_items_attributes: { '0' => line } }.merge(order)
        })
  end

  def newest_order
    TicketOrder.order(:id).last
  end

  def state(order)
    order.class.find(order.id).attributes.except('updated_at')
  end

  describe 'placing an order' do
    it "puts it on the user's own performance and theater, where they and staff see it and other theaters do not" do
      as(:producer_own)

      expect { expect(enter_order).to be_authorized }.to change(TicketOrder, :count).by(1)
      order = newest_order
      expect(order).to have_attributes(status: Order::PROCESSED, performance_id: world.performance_a.id,
                                       theater_id: world.theater_a.id)
      expect(order.ticket_line_items.map(&:ticket_class_id)).to eq([own_class.id])
      expect(Order.allowed_for(world.user(:producer_own))).to include(order)
      expect(Order.allowed_for(world.user(:producer_other))).not_to include(order)
      expect(ask(:get, "/admin/ticket_orders/#{order.id}")).to be_authorized

      reset!
      as(:producer_other)
      expect(ask(:get, "/admin/ticket_orders/#{order.id}")).to be_admin_denied
    end

    it 'does not take the fulfil buttons from a theater user' do
      as(:producer_own)
      expect(PrintingService).not_to receive(:print_order)

      ['Fulfill', 'Print Tickets'].each do |label|
        expect { expect(enter_order(action: label)).to be_admin_denied }.not_to change(Order, :count)
      end
    end

    it 'is open to each theater user of the theater' do
      %i[producer_resident_own producer_multi].each do |persona|
        as(persona)

        expect { expect(enter_order).to be_authorized }.to change(TicketOrder, :count).by(1)
        expect(newest_order.theater_id).to eq(world.theater_a.id)
        reset!
      end
    end

    it 'starts from the order form for their own production' do
      as(:producer_own)

      expect(ask(:post, '/admin/ticket_orders/new_for_production',
                 params: { new_production_id: world.production_a.id })).to be_authorized
      expect(response).to have_http_status(:ok)
      expect(response.body).to include(world.production_a.name)
    end
  end

  describe 'a held order' do
    let!(:held) do
      cash.update_columns(allow_theater_user_holds: true)
      FactoryBot.create(:ticket_order, :for_a_single_ticket, performance: world.performance_a, status: Order::HOLD,
                                                             address: world.patron_order_a)
    end

    before { as(:producer_own) }

    it 'opens for editing' do
      expect(held.reload).to have_attributes(status: Order::HOLD, theater_id: world.theater_a.id)
      expect(ask(:get, "/admin/ticket_orders/#{held.id}/edit")).to be_authorized
      expect(response).to have_http_status(:ok)
      expect(response.body).to include(world.patron_order_a.last_name)
      expect(ask(:get, "/admin/orders/#{held.id}")).to be_authorized
      expect(response).to redirect_to("/admin/orders/#{held.id}/edit")
    end

    it 'is saved again as held with what was changed' do
      outcome = ask(:patch, "/admin/ticket_orders/#{held.id}",
                    params: { submit_action: 'Hold',
                              ticket_order: { hold_under: 'Opening party', notes: 'Back row',
                                              performance_code: world.performance_a.performance_code } })

      expect(outcome).to be_authorized
      expect(held.reload).to have_attributes(status: Order::HOLD, hold_under: 'Opening party', notes: 'Back row',
                                             performance_id: world.performance_a.id)
    end

    it 'is placed' do
      line = held.ticket_line_items.first
      outcome = ask(:patch, "/admin/ticket_orders/#{held.id}",
                    params: { submit_action: 'Place Order',
                              ticket_order: { performance_code: world.performance_a.performance_code,
                                              payment_type_id: cash.id,
                                              ticket_line_items_attributes: {
                                                '0' => own_line.merge(id: line.id)
                                              } } })

      expect(outcome).to be_authorized
      expect(held.reload.status).to eq(Order::PROCESSED)
    end

    it 'is cancelled while its production is in season seating, and only then' do
      expect(ask(:post, "/admin/ticket_orders/#{held.id}/cancel_held_during_seating")).to be_authorized
      expect(Order.exists?(held.id)).to be(true)

      world.production_a.update_columns(status: Production::SEASONSEATING)
      expect(ask(:post, "/admin/ticket_orders/#{held.id}/cancel_held_during_seating")).to be_authorized
      expect(Order.exists?(held.id)).to be(false)
    end

    it 'is not held by a theater user of another theater' do
      reset!
      as(:producer_other)
      before = state(held)

      expect(ask(:patch, "/admin/ticket_orders/#{held.id}",
                 params: { submit_action: 'Hold', ticket_order: { notes: 'Changed' } })).to be_admin_denied
      expect(ask(:post, "/admin/ticket_orders/#{held.id}/cancel_held_during_seating")).to be_admin_denied
      expect(state(held)).to eq(before)
    end
  end

  describe 'a settled order' do
    let(:order) { world.ticket_order_a }

    before { as(:producer_own) }

    it 'is shown with its patron and without the box office actions' do
      expect(ask(:get, "/admin/ticket_orders/#{order.id}")).to be_authorized
      expect(response.body).to include(world.patron_order_a.last_name)
      expect(response.body).not_to include('exchange_ticket_orders', 'refund_orders', '/cancel', '/reprint', '/split')
    end

    it 'takes a note, through either notes address' do
      [["/admin/ticket_orders/#{order.id}/update_notes", 'First note'],
       ["/admin/orders/#{order.id}/update_notes", 'Second note']].each do |path, note|
        outcome = ask(:post, path, params: { notes: note, ticket_order: { hold_under: 'Smith family' } })

        expect(outcome).to be_authorized
        expect(flash[:notice]).to eq('Note updated.')
        expect(order.reload).to have_attributes(notes: note, hold_under: 'Smith family')
      end
    end

    it 'has its confirmation sent again' do
      expect_any_instance_of(TicketOrder).to receive(:resend_confirmation!)

      expect(ask(:get, "/admin/ticket_orders/#{order.id}/resend_confirmation")).to be_authorized
      expect(flash[:notice]).to eq('Confirmation email resent')
    end

    it 'answers the wheelchair switch' do
      outcome = ask(:patch, "/admin/ticket_orders/#{order.id}/set_wheelchair", params: { seat_assignment_id: 0 })

      expect(outcome).to be_authorized
      expect(flash[:error]).to eq('That seat is not on this order.')
    end

    it 'keeps its status when a theater user posts another, and still takes the rest of the form' do
      [Order::CANCELED, Order::REFUNDED, Order::FULFILLED, Order::UNCLAIMED, Order::HOLD].each do |status|
        outcome = ask(:patch, "/admin/ticket_orders/#{order.id}",
                      params: { submit_action: 'Update Note', ticket_order: { status: status, notes: status } })

        expect(outcome).to be_authorized
        expect(order.reload).to have_attributes(status: Order::PROCESSED, notes: status)
      end
    end

    it 'is not fulfilled or printed by a theater user posting the fulfil buttons' do
      expect(PrintingService).not_to receive(:print_order)
      held = FactoryBot.create(:ticket_order, :for_a_single_ticket, :paid_with_cash,
                               performance: world.performance_a, address: world.patron_order_a)
      held.update_column(:status, Order::HOLD)

      [order, held].each do |target|
        before = state(target)
        ['Fulfill', 'Print Tickets', 'print tickets'].each do |label|
          outcome = ask(:patch, "/admin/ticket_orders/#{target.id}",
                        params: { submit_action: label, ticket_order: { notes: 'by button' } })

          expect(outcome).to be_admin_denied
          expect(state(target)).to eq(before)

          outcome = ask(:patch, "/admin/ticket_orders/#{target.id}",
                        params: { commit: label, ticket_order: { notes: 'by button' } })

          expect(outcome).to be_admin_denied
          expect(state(target)).to eq(before)
        end
      end
    end

    it 'is fulfilled by the same button for staff as before' do
      reset!
      as(:box_office)
      expect(PrintingService).to receive(:print_order).with(order.id, batch_type: :individual).and_return('batch-1')

      outcome = ask(:patch, "/admin/ticket_orders/#{order.id}",
                    params: { submit_action: 'Print Tickets', ticket_order: { notes: 'by button' } })

      expect(outcome).to be_authorized
    end

    it 'takes a posted status from staff as before' do
      reset!
      as(:box_office)

      ask(:patch, "/admin/ticket_orders/#{order.id}",
          params: { submit_action: 'Update Note', ticket_order: { status: Order::FULFILLED } })

      expect(order.reload.status).to eq(Order::FULFILLED)
    end
  end

  describe 'a donation credited to their theater' do
    it 'is shown and takes a note' do
      order = world.donation_order_a
      as(:producer_own)

      expect(ask(:get, "/admin/donation_orders/#{order.id}")).to be_authorized
      expect(response.body).to include(world.patron_donor_a.last_name)
      expect(ask(:post, "/admin/orders/#{order.id}/update_notes",
                 params: { notes: 'Thanked', donation_order: { hold_under: '' } })).to be_authorized
      expect(order.reload.notes).to eq('Thanked')
    end
  end

  describe 'what the order form posts' do
    before { as(:producer_own) }

    it 'cannot make a new order settled without placing it' do
      expect(enter_order(action: 'Update Note', order: { status: Order::PROCESSED })).to be_authorized

      expect(TicketOrder.where(status: Order::PROCESSED).where.not(id: world.ticket_order_a.id)
                        .where(theater_id: world.theater_a.id)).to be_empty
    end

    it "takes the ticket class from the performance, whatever class id is posted" do
      foreign = world.ticket_class_b

      expect { enter_order(line: own_line.merge(ticket_class_id: foreign.id)) }.to change(TicketOrder, :count).by(1)
      expect(newest_order.ticket_line_items.map(&:ticket_class_id)).to eq([own_class.id])
    end

    it "makes no order from a class code the performance does not have" do
      foreign = world.ticket_class_b
      foreign.update_columns(class_code: 'OTHERB')

      expect { enter_order(line: { ticket_class_id: foreign.id, ticket_class_code: 'OTHERB', ticket_count: 1 }) }
        .not_to change(Order, :count)
      expect(LineItem.where(ticket_class_id: foreign.id).pluck(:order_id)).to eq([world.ticket_order_b.id])
    end

    it "makes no order under another order's uuid, and leaves that order alone" do
      other = world.ticket_order_b
      before = state(other)

      expect { enter_order(uuid: other.uuid) }.not_to change(Order, :count)
      expect(state(other)).to eq(before)
      expect(Order.where(uuid: other.uuid).pluck(:id)).to eq([other.id])
    end

    it "does not take over a seat of another theater's performance named by its id" do
      other = FactoryBot.create(:ticket_order, :for_a_pair_of_tickets, :reserved_seating, :paid_with_cash)
      seat = other.seats.first
      before = seat.attributes.except('updated_at')

      enter_order(line: own_line.merge(seat_assignment_id: seat.id))

      expect(seat.reload.attributes.except('updated_at')).to eq(before)
      expect(other.reload.seats.count).to eq(2)
    end

    it "attaches the order to the patron typed in, not to a patron named by id" do
      other = world.patron_order_b
      before = other.attributes

      expect do
        enter_order(order: { address_id: other.id,
                             address_attributes: { id: other.id, full_name: 'Someone Else', email: 'else@example.com' } })
      end.to change(TicketOrder, :count).by(1)
      expect(newest_order.address_id).not_to eq(other.id)
      expect(other.reload.attributes).to eq(before)
    end
  end
end
