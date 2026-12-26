require 'rails_helper'

RSpec.describe Admin::OrderActionsHelper, type: :helper do
  describe '#can_cancel_held_during_seating?' do
    let(:production) { FactoryBot.create(:production, status: Production::SEASONSEATING) }
    let(:performance) { FactoryBot.create(:performance, production: production) }
    let(:order) do
      FactoryBot.create(:ticket_order, :for_a_single_ticket, performance: performance, status: Order::HOLD)
    end
    let(:theater_user) { FactoryBot.create(:user, :producer, theaters: [production.theater]) }
    let(:user) { theater_user }

    before do
      ability = Ability.new(user)
      allow(helper).to receive(:can?) { |action, subject| ability.can?(action, subject) }
    end

    it 'is true for a held or processing order in season seating, for a theater user of its theater' do
      expect(helper.can_cancel_held_during_seating?(order)).to be(true)

      order.update_columns(status: Order::PROCESSING)
      expect(helper.can_cancel_held_during_seating?(order)).to be(true)
    end

    it 'is false once the order is settled' do
      order.update_columns(status: Order::PROCESSED)

      expect(helper.can_cancel_held_during_seating?(order)).to be(false)
    end

    it 'is false when the production is not in season seating' do
      production.update_columns(status: Production::ACTIVE)

      expect(helper.can_cancel_held_during_seating?(order.reload)).to be(false)
    end

    it 'is false for an order that is not saved or has no performance' do
      expect(helper.can_cancel_held_during_seating?(TicketOrder.new(status: Order::HOLD))).to be(false)
    end

    context 'with a theater user of another theater' do
      let(:user) { FactoryBot.create(:user, :producer, theaters: [FactoryBot.create(:theater)]) }

      it 'is false' do
        expect(helper.can_cancel_held_during_seating?(order)).to be(false)
      end
    end
  end
end
