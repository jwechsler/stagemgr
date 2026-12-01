require 'rails_helper'

RSpec.describe Order, type: :model do
  describe '#payments order' do
    let(:order) { FactoryBot.create(:ticket_order, :for_a_pair_of_tickets) }
    let(:cash) { FactoryBot.create(:cash_payment_type) }
    let(:written_at) { Time.zone.local(2025, 3, 4, 19, 30, 15) }

    # payments.created_at holds whole seconds, so rows written in the same
    # second really tie on it.
    def cash_payments_written_in_one_second(count)
      payments = Array.new(count) { |i| FactoryBot.create(:cash_payment, order: order, payment_type: cash, amount: i + 1) }
      payments.each { |payment| payment.update_columns(created_at: written_at) }
      expect(Payment.where(order_id: order.id, type: 'CashPayment').count).to eq(count)
      payments
    end

    it 'reads payments in ascending id when several share a created_at second' do
      ids = cash_payments_written_in_one_second(4).map(&:id)

      expect(Order.find(order.id).payments.map(&:id)).to eq(ids.sort)
    end

    it 'reads payments in ascending id when preloaded' do
      ids = cash_payments_written_in_one_second(4).map(&:id)

      expect(Order.preload(:payments).find(order.id).payments.map(&:id)).to eq(ids.sort)
      expect(Order.includes(:payments).find(order.id).payments.map(&:id)).to eq(ids.sort)
    end

    it 'takes first and last as the lowest and highest id' do
      ids = cash_payments_written_in_one_second(3).map(&:id)
      payments = Order.find(order.id).payments

      expect([payments.first.id, payments.last.id]).to eq(ids.minmax)
    end

    it 'reads payments in id order even when a lower id has a later created_at' do
      early, late = Array.new(2) { |i| FactoryBot.create(:cash_payment, order: order, payment_type: cash, amount: i + 1) }
      early.update_columns(created_at: written_at + 1.day)
      late.update_columns(created_at: written_at)

      expect(Order.find(order.id).payments.map(&:id)).to eq([early.id, late.id])
      expect(Order.preload(:payments).find(order.id).payments.map(&:id)).to eq([early.id, late.id])
    end
  end
end
