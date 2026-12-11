require 'rails_helper'
require Rails.root.join('db/migrate/20261211120200_backfill_paper_fulfillment')

RSpec.describe BackfillPaperFulfillment do
  let(:stamped_long_ago) { Time.current.change(usec: 0) - 30.days }

  def migrate!
    ActiveRecord::Migration.suppress_messages { described_class.new.up }
  end

  # A paid ticket order moved straight to +status+, as the pre-digital print
  # path left it: no channel, no time, and an updated_at the backfill must keep.
  def ticket_order_in(status, fulfilled_via: nil)
    order = FactoryBot.create(:ticket_order, :for_a_pair_of_tickets, :paid_with_cash)
    order.update_columns(status: status, fulfilled_via: fulfilled_via, fulfilled_at: nil,
                         updated_at: stamped_long_ago)
    order
  end

  def stored(order)
    Order.where(id: order.id).pick(:fulfilled_via, :fulfilled_at, :updated_at, :status)
  end

  it 'stamps paper on a Fulfilled ticket order holding an in-person ticket' do
    order = ticket_order_in(Order::FULFILLED)

    migrate!

    expect(stored(order)).to eq(['paper', nil, stamped_long_ago, Order::FULFILLED])
  end

  it 'leaves an order already stamped digital alone' do
    order = ticket_order_in(Order::FULFILLED, fulfilled_via: 'digital')

    expect { migrate! }.not_to(change { stored(order) })
    expect(stored(order).first).to eq('digital')
  end

  it 'leaves a Processed order alone' do
    order = ticket_order_in(Order::PROCESSED)

    expect { migrate! }.not_to(change { stored(order) })
    expect(stored(order).first).to be_nil
  end

  it 'leaves a Fulfilled order holding only virtual tickets alone' do
    order = ticket_order_in(Order::FULFILLED)
    stream = FactoryBot.create(:ticket_class, production: order.performance.production, class_code: 'BFSTRM',
                                              admission: 'virtual', holds_seats: false)
    TicketLineItem.where(order_id: order.id).update_all(ticket_class_id: stream.id)

    expect { migrate! }.not_to(change { stored(order) })
    expect(stored(order).first).to be_nil
  end

  it 'leaves a non-ticket order alone' do
    donation = FactoryBot.create(:donation_order)
    donation.update_columns(status: Order::FULFILLED, fulfilled_via: nil, updated_at: stamped_long_ago)

    expect { migrate! }.not_to(change { stored(donation) })
    expect(stored(donation).first).to be_nil
  end
end
