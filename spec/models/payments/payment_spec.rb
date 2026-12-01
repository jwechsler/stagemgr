require 'rails_helper'

RSpec.describe Payment, type: :model do
  # Referencing every class under app/models/payments loads each STI subclass,
  # so Payment.descendants is complete whatever else the run autoloaded.
  let(:payment_classes) do
    Rails.root.glob('app/models/payments/*.rb').map { |path| path.basename('.rb').to_s.camelize.constantize }
  end

  describe 'default order' do
    it 'has no default scope on Payment or any of its subclasses' do
      expect(payment_classes).to include(Payment)
      expect(Payment.descendants).to match_array(payment_classes - [Payment])
      expect(Payment.descendants.size).to eq(13)

      payment_classes.each do |klass|
        expect(klass.default_scopes).to be_empty, "#{klass} has a default scope"
        expect(klass.all.order_values).to be_empty, "#{klass}.all carries an ORDER BY"
      end
    end

    it 'runs a grouped sum under ONLY_FULL_GROUP_BY without reorder' do
      sql_mode = ActiveRecord::Base.connection.select_value('SELECT @@SESSION.sql_mode')
      expect(sql_mode.split(',')).to include('ONLY_FULL_GROUP_BY')

      order = FactoryBot.create(:ticket_order, :for_a_pair_of_tickets)
      cash = FactoryBot.create(:cash_payment_type)
      FactoryBot.create(:cash_payment, order: order, payment_type: cash, amount: 3)
      FactoryBot.create(:cash_payment, order: order, payment_type: cash, amount: 4)

      expect(Payment.where(order_id: order.id).group(:type).sum(:amount)).to eq('CashPayment' => 7)
      expect(CashPayment.where(order_id: order.id).group(:order_id).sum(:amount)).to eq(order.id => 7)
    end
  end

  describe 'first and last' do
    it 'are the lowest and highest id, at class level and through an order' do
      order = FactoryBot.create(:ticket_order, :for_a_pair_of_tickets)
      cash = FactoryBot.create(:cash_payment_type)
      payments = Array.new(3) { |i| FactoryBot.create(:cash_payment, order: order, payment_type: cash, amount: i + 1) }
      # Reverse the created_at order so neither first nor last can follow it.
      payments.each_with_index { |payment, i| payment.update_columns(created_at: Time.zone.local(2025, 3, 10 - i)) }
      all_ids = Payment.pluck(:id)

      expect([Payment.first.id, Payment.last.id]).to eq(all_ids.minmax)
      reloaded = Order.find(order.id).payments
      expect([reloaded.first.id, reloaded.last.id]).to eq(payments.map(&:id).minmax)
    end
  end
end
