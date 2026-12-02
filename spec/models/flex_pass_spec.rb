require 'rails_helper'

RSpec.describe FlexPass, type: :model do
  describe 'expiration job enqueueing' do
    it 'enqueues expiration once the creating transaction commits' do
      expect(Resque).to receive(:enqueue_in).with(anything, ExpireFlexPass, anything)

      FactoryBot.create(:flex_pass_order)
    end

    it 'does not enqueue expiration when the creating transaction rolls back' do
      expect(Resque).not_to receive(:enqueue_in)

      Order.transaction do
        FactoryBot.create(:flex_pass_order)
        raise ActiveRecord::Rollback
      end
    end
  end

  describe 'usage scopes' do
    let(:offer) { FactoryBot.create(:flex_pass_offer, number_of_tickets: 3) }

    before { allow(Resque).to receive(:enqueue_in) }

    def sell_pass
      FactoryBot.create(:flex_pass_order, flex_pass_offer: offer).flex_pass_line_item.flex_pass
    end

    it 'splits passes at today: expiring today is unexpired' do
      today = sell_pass.tap { |pass| pass.update_columns(expiration_date: Date.current) }
      yesterday = sell_pass.tap { |pass| pass.update_columns(expiration_date: Date.current - 1) }

      expect(FlexPass.unexpired).to contain_exactly(today)
      expect(FlexPass.expired).to contain_exactly(yesterday)
    end

    it 'counts only flex pass payments as tickets redeemed' do
      pass = sell_pass
      FactoryBot.create(:flex_pass_payment, order: pass.order, flex_pass: pass, number_of_tickets: 2)
      FactoryBot.create(:cash_payment, order: pass.order, amount: 10).update_columns(flex_pass_id: pass.id, number_of_tickets: 1)

      expect(FlexPass.with_tickets_redeemed.find(pass.id).tickets_redeemed).to eq(2)
    end

    it 'treats active, unexpired passes with tickets left as outstanding' do
      outstanding = sell_pass
      sell_pass.update_columns(active: false)
      sell_pass.update_columns(expiration_date: Date.current - 1)
      exhausted = sell_pass
      FactoryBot.create(:flex_pass_payment, order: exhausted.order, flex_pass: exhausted, number_of_tickets: 3)

      expect(FlexPass.outstanding).to contain_exactly(outstanding)
      expect(FlexPass.outstanding.with_tickets_redeemed.count(:all)).to eq(1)
    end

    it 'reads flex pass payments in ascending id when several share a created_at second' do
      pass = sell_pass
      payments = Array.new(3) do
        FactoryBot.create(:flex_pass_payment, order: pass.order, flex_pass: pass, number_of_tickets: 1)
      end
      payments.each { |payment| payment.update_columns(created_at: Time.zone.local(2025, 3, 4, 19, 30, 15)) }
      expect(Payment.where(flex_pass_id: pass.id, type: 'FlexPassPayment').count).to eq(3)

      expect(FlexPass.find(pass.id).flex_pass_payments.map(&:id)).to eq(payments.map(&:id).sort)
      expect(FlexPass.preload(:flex_pass_payments).find(pass.id).flex_pass_payments.map(&:id))
        .to eq(payments.map(&:id).sort)
    end

    it 'reads flex pass payments in id order even when a lower id has a later created_at' do
      pass = sell_pass
      early, late = Array.new(2) do
        FactoryBot.create(:flex_pass_payment, order: pass.order, flex_pass: pass, number_of_tickets: 1)
      end
      early.update_columns(created_at: Time.zone.local(2025, 3, 5, 19, 30, 15))
      late.update_columns(created_at: Time.zone.local(2025, 3, 4, 19, 30, 15))

      expect(FlexPass.find(pass.id).flex_pass_payments.map(&:id)).to eq([early.id, late.id])
    end
  end
end
