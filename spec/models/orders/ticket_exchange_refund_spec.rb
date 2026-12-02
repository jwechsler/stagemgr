require 'rails_helper'

# Exchange-and-refund: the price difference goes back to the original cash,
# check or card payments as RefundPayments on the ORIGINAL order, and the
# Stripe call is the last step before commit.
RSpec.describe 'TicketOrder#exchange_and_refund_from!' do
  let(:gateway) { double('gateway') }
  let(:success) { double('response', success?: true, authorization: 're_test') }
  let(:decline) { double('response', success?: false, message: 'card_declined', authorization: nil) }

  before { allow(PaymentProcessing).to receive(:gateway).and_return(gateway) }

  # A second performance of the same production with a $1.00 ticket class, and
  # a pair-of-tickets order against it (total_due 2.00), mirroring the
  # down-price fixture in ticket_order_spec.rb.
  def cheaper_exchange_for(original)
    # The class must exist before the performance is saved so it auto-attaches an allocation.
    cheap_class = FactoryBot.create(:ticket_class, ticket_price: 1.0, class_code: 'EXCH',
                                                   production: original.performance.production)
    performance2 = original.performance.dup
    performance2.performance_date = original.performance.performance_date + 1.day
    performance2.performance_code += 'R'
    performance2.save!
    performance2.reload
    exchange = FactoryBot.create(:ticket_order, :for_a_pair_of_tickets, performance: performance2)
    exchange.ticket_line_items[0].ticket_class = cheap_class
    exchange.uuid = 'exch-uuid'
    exchange
  end

  def same_price_exchange_for(original)
    performance2 = original.performance.dup
    performance2.performance_date = original.performance.performance_date + 1.day
    performance2.performance_code += 'S'
    performance2.save!
    performance2.reload
    FactoryBot.create(:ticket_order, :for_a_pair_of_tickets, performance: performance2)
  end

  def pay_by_card!(order, amount)
    order.payments << FactoryBot.build(:credit_card_payment, amount: amount,
                                                             transaction_id: 'pi_test', confirmation_code: 'pi_test')
  end

  def settle!(order)
    order.status = Order::PROCESSED
    order.save!
    order
  end

  context 'when the original is itself an exchange of a card order' do
    let(:first) { FactoryBot.create(:ticket_order, :for_a_pair_of_tickets, :paid_with_credit_card) }
    let(:card) { first.payments.grep(CreditCardPayment).first }
    let(:original) do
      same_price_exchange_for(first).tap { |order| order.exchange_and_process_from!(first) }.reload
    end

    it 'refunds the difference to the card on the earlier order and leaves every order balanced' do
      exchange = cheaper_exchange_for(original)
      difference = original.total_paid - exchange.total_due
      expect(difference).to be > 0
      expect(gateway).to receive(:refund)
        .with((difference * 100).to_i, 'TEST_TRANSACTION', hash_including(idempotency_key: 'exch-uuid-refund-0'))
        .once.and_return(success)

      exchange.exchange_and_refund_from!(original)

      refund = RefundPayment.find_by!(payment_id: card.id)
      expect(refund).to have_attributes(amount: -difference, order_id: first.id)
      expect(card.reload.refundable_amount).to eq(card.amount - difference)
      expect([first, original].map { |order| order.reload.total_paid }).to eq([0, 0])
      expect(original.status).to eq(Order::EXCHANGED)
      expect(exchange.reload.total_paid).to eq(exchange.total_due)
    end

    it 'settles to zero on every order when the new order is refunded afterwards' do
      exchange = cheaper_exchange_for(original)
      refunded_cents = []
      responses = [success, double('response', success?: true, authorization: 're_second')]
      allow(gateway).to receive(:refund) do |cents, *|
        refunded_cents << cents
        responses.shift
      end
      exchange.exchange_and_refund_from!(original)

      exchange.reload.refund!

      expect([first, original, exchange].map { |order| order.reload.total_paid }).to eq([0, 0, 0])
      expect(refunded_cents.sum).to eq((card.amount * 100).to_i)
    end
  end

  context 'when the original was paid by card' do
    let(:original) { FactoryBot.create(:ticket_order, :for_a_pair_of_tickets, :paid_with_credit_card) }
    let(:card) { original.payments.grep(CreditCardPayment).first }

    it 'refunds the difference to the card and balances both orders' do
      exchange = cheaper_exchange_for(original)
      difference = original.total_paid - exchange.total_due
      expect(difference).to be > 0
      expect(gateway).to receive(:refund)
        .with((difference * 100).to_i, 'TEST_TRANSACTION', hash_including(idempotency_key: 'exch-uuid-refund-0'))
        .once.and_return(success)

      exchange.exchange_and_refund_from!(original)

      original.reload
      expect(original.status).to eq(Order::EXCHANGED)
      expect(original.total_paid).to eq(0)
      expect(original.payments.map(&:class)).to contain_exactly(CreditCardPayment, ExchangePayment, RefundPayment)

      refund = original.payments.grep(RefundPayment).first
      expect(refund.amount).to eq(-difference)
      expect(refund.source_payment).to eq(card)
      expect(refund.payment_type).to eq(card.payment_type)
      expect(refund.confirmation_code).to eq('re_test')
      expect(refund.note).to eq("Refund for exchange to order ##{exchange.id}")

      offset = original.payments.grep(ExchangePayment).first
      expect(offset.amount).to eq(-exchange.total_due)

      exchange.reload
      expect(exchange.status).to eq(Order::PROCESSED)
      expect(exchange.total_paid).to eq(exchange.total_due)
      expect(exchange.payments.override_payments_only).to be_empty
      expect(exchange.payments.grep(CreditCardPayment)).to be_empty
      expect(exchange.exchange_source_id).to eq(original.id)
    end

    it 'rolls back the whole exchange when the gateway declines' do
      exchange = cheaper_exchange_for(original)
      allow(gateway).to receive(:refund).and_return(decline)
      payment_count = Payment.count

      expect { exchange.exchange_and_refund_from!(original) }.to raise_error(CannotProcessPayment, 'card_declined')

      original.reload
      expect(original.status).to eq(Order::PROCESSED)
      expect(original.payments.size).to eq(1)
      expect(Order.where(exchange_source_id: original.id)).to be_empty
      expect(Payment.count).to eq(payment_count)
      expect(RefundPayment.count).to eq(0)
    end

    it 'exchanges an even swap without refunding anything' do
      exchange = same_price_exchange_for(original)
      expect(gateway).not_to receive(:refund)

      exchange.exchange_and_refund_from!(original)

      expect(exchange).to be_refund_not_needed
      expect(exchange.reload.status).to eq(Order::PROCESSED)
      expect(original.reload.status).to eq(Order::EXCHANGED)
      expect(RefundPayment.count).to eq(0)
      expect(exchange.total_paid).to eq(exchange.total_due)
    end

    it 'refuses when the new order costs more, naming the increase' do
      exchange = same_price_exchange_for(original)
      exchange.ticket_line_items[0].ticket_class =
        FactoryBot.create(:ticket_class, ticket_price: 100.0, class_code: 'DEAR',
                                         production: exchange.performance.production)
      expect(gateway).not_to receive(:refund)

      expect { exchange.exchange_and_refund_from!(original) }
        .to raise_error(ExchangeRefundable::RefundNotPossible, /Nothing to refund: the new order costs \$[\d.]+ more/)
      expect(original.reload.status).to eq(Order::PROCESSED)
      expect(Order.where(exchange_source_id: original.id)).to be_empty
    end

    it 'still writes off the difference as a Carryover on a plain exchange' do
      exchange = cheaper_exchange_for(original)
      difference = original.total_paid - exchange.total_due
      expect(gateway).not_to receive(:refund)

      exchange.exchange_and_process_from!(original)

      expect(exchange.total_override_payments).to eq(-difference)
      expect(RefundPayment.count).to eq(0)
    end
  end

  # Equal tenders tie on amount in create_offset_payments and
  # eligible_refund_offsets, so the refund sequence, and with it each Stripe
  # idempotency key, falls back on the order payments are read in.
  context 'when the original was paid with two equal cards' do
    def split_card_original(written_at)
      original = FactoryBot.create(:ticket_order, :for_a_pair_of_tickets,
                                   payment_type: FactoryBot.create(:credit_card_payment_type))
      half = original.total_due / 2
      cards = %w[pi_first pi_second].map do |txn|
        FactoryBot.create(:credit_card_payment, order: original, amount: half,
                                                transaction_id: txn, confirmation_code: txn)
      end
      expect(Payment.where(order_id: original.id, type: 'CreditCardPayment').count).to eq(2)
      cards.zip(written_at).each { |card, at| card.update_columns(created_at: at) }
      settle!(original.reload)
      [original, cards]
    end

    def refund_calls_for_exchange_of(original)
      exchange = cheaper_exchange_for(original)
      calls = []
      allow(gateway).to receive(:refund) do |cents, txn, options|
        calls << [cents, txn, options[:idempotency_key]]
        double('response', success?: true, authorization: "re_#{txn}")
      end
      expect(original.total_paid - exchange.total_due).to be > original.total_paid / 2
      exchange.exchange_and_refund_from!(original)
      [calls, exchange]
    end

    it 'refunds the lower-id card first, as refund-0, and the other as refund-1, when both were written in the same second' do
      second = Time.zone.local(2025, 3, 4, 19, 30, 15)
      original, cards = split_card_original([second, second])
      paid = original.total_paid

      calls, exchange = refund_calls_for_exchange_of(original)

      half_cents = (cards.first.amount * 100).to_i
      rest_cents = ((paid - exchange.total_due - cards.first.amount) * 100).to_i

      expect(calls).to eq([[half_cents, 'pi_first', 'exch-uuid-refund-0'],
                           [rest_cents, 'pi_second', 'exch-uuid-refund-1']])
      expect(RefundPayment.where(payment_id: cards.map(&:id)).order(:id).map(&:payment_id)).to eq(cards.map(&:id))
    end

    it 'still refunds the lower-id card first when it was written later' do
      second = Time.zone.local(2025, 3, 4, 19, 30, 15)
      original, cards = split_card_original([second + 1.day, second])

      calls, = refund_calls_for_exchange_of(original)

      expect(calls.map { |_cents, txn, key| [txn, key] }).to eq([%w[pi_first exch-uuid-refund-0], %w[pi_second exch-uuid-refund-1]])
      expect(RefundPayment.where(payment_id: cards.map(&:id)).order(:id).map(&:payment_id)).to eq(cards.map(&:id))
    end
  end

  # Ruby's sort is not stable: on this platform it keeps equal keys in place
  # up to seven elements and reorders them from eight, so the eight-tender
  # examples fail without an explicit tie-break.
  context 'when the original was paid with several equal tenders' do
    def equal_tenders_on(order, count, factory, amount)
      Array.new(count) do |i|
        FactoryBot.create(factory, order: order, amount: amount, transaction_id: "pi_#{i}", confirmation_code: "pi_#{i}")
      end
    end

    it 'refunds three equal cards in id order, as refund-0, refund-1 and refund-2' do
      original = FactoryBot.create(:ticket_order, :for_a_pair_of_tickets,
                                   payment_type: FactoryBot.create(:credit_card_payment_type))
      third = (original.total_due / 3).round(2)
      cards = equal_tenders_on(original, 3, :credit_card_payment, third)
      settle!(original.reload)
      exchange = cheaper_exchange_for(original)
      expect(original.total_paid - exchange.total_due).to be > 2 * third
      calls = []
      allow(gateway).to receive(:refund) do |cents, txn, options|
        calls << [cents, txn, options[:idempotency_key]]
        double('response', success?: true, authorization: "re_#{txn}")
      end

      exchange.exchange_and_refund_from!(original)

      expect(calls.map { |_cents, txn, key| [txn, key] })
        .to eq([%w[pi_0 exch-uuid-refund-0], %w[pi_1 exch-uuid-refund-1], %w[pi_2 exch-uuid-refund-2]])
      expect(calls.first(2).map(&:first)).to eq([(third * 100).to_i] * 2)
      expect(RefundPayment.where(payment_id: cards.map(&:id)).order(:id).map(&:payment_id)).to eq(cards.map(&:id))
    end

    it 'offsets eight equal payments in id order' do
      original = FactoryBot.create(:ticket_order, :for_a_pair_of_tickets)
      tenders = equal_tenders_on(original, 8, :cash_payment, 5)

      offsets = TicketOrder.find(original.id).create_offset_payments

      expect(offsets.map(&:payment_id)).to eq(tenders.map(&:id))
    end

    it 'takes eight equal refund offsets in the order given' do
      original = FactoryBot.create(:ticket_order, :for_a_pair_of_tickets)
      offsets = equal_tenders_on(original, 8, :cash_payment, 5).map(&:new_exchange_offset_payment)

      expect(original.send(:eligible_refund_offsets, offsets).map(&:payment_id)).to eq(offsets.map(&:payment_id))
    end
  end

  context 'when the original carried an exchange service fee the theater keeps' do
    it 'refunds only the ticket difference and leaves the fee on the original' do
      original = FactoryBot.create(:ticket_order, :for_a_pair_of_tickets, :with_twenty_dollar_service_item)
      pay_by_card!(original, original.total_due)
      settle!(original)
      fee = original.service_line_items.sum(:amount)
      exchange = cheaper_exchange_for(original)
      ticket_difference = original.total_paid - fee - exchange.total_due
      expect(gateway).to receive(:refund).with((ticket_difference * 100).to_i, 'pi_test', anything).and_return(success)

      exchange.exchange_and_refund_from!(original)

      original.reload
      expect(original.payments.grep(RefundPayment).sum(&:amount)).to eq(-ticket_difference)
      expect(original.total_paid).to eq(fee)
      expect(exchange.reload.total_paid).to eq(exchange.total_due)
    end
  end

  context 'when the original was paid in cash' do
    it 'records the refund without a gateway call' do
      original = FactoryBot.create(:ticket_order, :for_a_pair_of_tickets, :paid_with_cash)
      exchange = cheaper_exchange_for(original)
      difference = original.total_paid - exchange.total_due
      expect(gateway).not_to receive(:refund)

      exchange.exchange_and_refund_from!(original)

      refund = original.reload.payments.grep(RefundPayment).first
      expect(refund.amount).to eq(-difference)
      expect(refund.display_name).to eq('Cash Refund')
      expect(refund.confirmation_code).to be_nil
      expect(original.total_paid).to eq(0)
      expect(exchange.reload.total_paid).to eq(exchange.total_due)
    end
  end

  context 'when the original was not paid with currency' do
    it 'refuses a flex pass original and leaves it untouched' do
      original = FactoryBot.create(:ticket_order, :for_a_pair_of_tickets, :paid_with_flex_pass)
      exchange = cheaper_exchange_for(original)
      exchange.payment_type = original.payment_type

      expect { exchange.exchange_and_refund_from!(original) }
        .to raise_error(ExchangeRefundable::RefundNotPossible)
      expect(original.reload.status).to eq(Order::PROCESSED)
      expect(RefundPayment.count).to eq(0)
    end

    it 'refuses when the cash portion cannot cover the difference' do
      original = FactoryBot.create(:ticket_order, :for_a_pair_of_tickets)
      cash_part = BigDecimal('1.00')
      original.payments << FactoryBot.build(:cash_payment, amount: cash_part)
      original.payments << FactoryBot.build(:external_payment, amount: original.total_due - cash_part)
      settle!(original)
      exchange = cheaper_exchange_for(original)
      expect(gateway).not_to receive(:refund)

      expect { exchange.exchange_and_refund_from!(original) }
        .to raise_error(ExchangeRefundable::RefundNotPossible, /Only \$1\.00 of/)
      expect(original.reload.payments.size).to eq(2)
      expect(Order.where(exchange_source_id: original.id)).to be_empty
    end
  end
end
