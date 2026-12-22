unless defined? InvalidCreditCard
  class InvalidCreditCard < StandardError
  end

  class CannotProcessPayment < StandardError
  end
end

class CreditCardPayment < CurrencyPayment
  # Metadata source on every refund the app sends to Stripe, so the
  # charge.refunded webhook (StripeRefundRecorder) knows it is the app's own.
  REFUND_SOURCE = 'stagemgr'.freeze
  STRIPE_REFUND_ID_PREFIX = 're_'.freeze

  belongs_to :address, optional: true

  attr_accessor :card_number, :card_verification_number

  # True from CreditCardPaymentType#build_uncharged_payment until #process!
  # succeeds. While set, the payment validates as it will once charged (the
  # confirmation code is still to come from the gateway), so an order can run
  # its full validation before the charge; it can never be saved.
  attr_accessor :awaiting_charge

  validates_credit_card_if_new :card_number,
                               :card_type, {}, :confirmation_code
  validates :card_type, presence: { if: :needs_confirmation_code? }
  validates :card_last_four, presence: { if: :needs_confirmation_code? }
  validates :card_number, presence: { if: :needs_confirmation_code? }
  validates :card_expiration_year, presence: { if: :needs_confirmation_code? }
  validates :card_expiration_month, presence: { if: :needs_confirmation_code? }
  validates :confirmation_code, presence: { unless: :awaiting_charge? }
  before_validation :set_defaults
  before_save :refuse_uncharged_save

  def needs_confirmation_code?
    confirmation_code.blank? && !awaiting_charge?
  end

  def awaiting_charge?
    awaiting_charge == true
  end

  def default_from_order
    self.address ||= order.address
    self.amount ||= order.current_total
    self.ip_address ||= order.ip_address
  end

  def set_defaults
    self.card_last_four ||= card_number.nil? ? '' : card_number[-4..]
  end

  def receipt_description
    ctype = case card_type
            when 'MasterCard'
              'MC'
            when 'American Express'
              'Amex'
            when 'Discover'
              'Dscvr'
            when 'master_card'
              'MC'
            else
              card_type
            end
    "#{ctype} ****#{card_last_four}::AUTH #{confirmation_code}"
  end

  def process!(order = nil)
    unless manually_authorized?(order || self.order)
      credit_card = create_credit_card
      billing_address = {
        name: "#{address.first_name} #{address.last_name}",
        address1: address.line1,
        address2: address.line2,
        city: address.city,
        state: address.state,
        zip: address.zipcode,
        country: 'US',
        phone: address.phone
      }

      gateway = PaymentProcessing.gateway

      order ||= self.order
      options = {
        ip: ip_address,
        billing_address: billing_address,
        email: address.email,
        order_id: order_id,
        description: order.description,
        idempotency_key: order.uuid
      }
      response = gateway.purchase(charge_amount, credit_card, options)

      # Authorize for the amount
      #     response = gateway.purchase(self.charge_amount, credit_card)

      if response.success?
        self.confirmation_code = response.authorization
        self.transaction_id = response.params['transaction_id'] || confirmation_code # Returned transaction id from paypal

      end

      raise CannotProcessPayment, response.message.to_s unless response.success?

    end
    self.awaiting_charge = false
    super
  end

  # Charged outside the app (e.g. on a terminal): staff allowed to confirm a card
  # entered the authorization code and the card's last four digits.
  def manually_authorized?(for_order)
    for_order&.manual_authorization_allowed == true && confirmation_code.present? && card_number.to_s.length == 4
  end

  # +idempotency_key+ lets a retried exchange-chain refund replay the same
  # Stripe refund instead of issuing a second one.
  def refund!(_cc_number = nil, note = nil, idempotency_key: nil)
    return unless create_refund_payment?

    CreditCardPayment.transaction do
      remaining = refundable_amount
      refund_payment = dup_for_refund
      refund_payment.amount = 0.0 - remaining
      refund_payment.ipn_track_id = nil
      order.payments << refund_payment

      response = refund_to_card!(cents(remaining), note: note, idempotency_key: idempotency_key)
      refund_payment.stripe_refund_id = refund_id_from(response)

      unless response.success?
        # Check if charge was already refunded in Stripe
        raise CannotProcessPayment, response.message unless response.message.include?('already been refunded')

        Rails.logger.warn("Charge #{transaction_id || confirmation_code} already refunded in Stripe, reconciling order record")

        # Get the actual refunded amount from Stripe
        actual_refund_amount = get_stripe_refund_amount

        if actual_refund_amount.nil?
          # If we can't retrieve the amount from Stripe, assume it was refunded for the full amount
          # This can happen if the charge was refunded outside our system or with different API keys
          Rails.logger.warn("Could not retrieve actual refund amount from Stripe, assuming full refund of #{amount}")
          actual_refund_amount = charge_amount # Use the original charge amount
        end

        # Stripe's total includes any partial refund already recorded against
        # this charge; this refund row carries only the rest.
        refund_payment.amount = 0.0 - ((actual_refund_amount / 100.0) - (amount - remaining))
        refund_payment.save!

        # If there's a difference between what Stripe refunded and order amount,
        # create a carryover payment for the difference
        difference = amount - (actual_refund_amount / 100.0)
        if difference.abs > 0.01 # Allow for rounding errors
          carryover = PriceOverridePayment.new(
            amount: -difference,
            order: order,
            source_payment_type: payment_type
          )
          carryover.save!
          Rails.logger.info("Created carryover payment of #{-difference} for difference between order (#{amount}) and Stripe refund (#{actual_refund_amount / 100.0})")
        end

        # Reconciled: leave the block normally so the transaction commits the
        # rows above. (`return` here committed on 6.1 but rolls back on 7.0.)
        next

      end

      refund_payment.save!
    end
  end

  # Returns this charge's money without recording a refund payment, for a
  # charge whose order is being rolled back (ChargeAfterChecks). Returns the
  # gateway response.
  def reverse_charge!(note)
    refund_to_card!(charge_amount, note: note)
  end

  # Partial refund against this charge for a RefundPayment recorded on the same
  # order. Raises CannotProcessPayment on a gateway failure so the caller's
  # transaction rolls back. The gateway's refund id (re_...) is stored on the
  # refund row; BogusGateway returns none.
  def return_funds!(refund_payment)
    response = refund_to_card!(refund_payment.refund_cents,
                               note: refund_payment.note,
                               idempotency_key: refund_payment.idempotency_key)
    raise CannotProcessPayment, response.message.to_s unless response.success?

    refund_payment.confirmation_code = response.authorization
    refund_payment.transaction_id = response.authorization
    refund_payment.stripe_refund_id = refund_id_from(response)
  end

  def payment_info
    "#{card_type} ending in #{card_last_four.nil? ? '????' : card_last_four.to_s}"
  end

  def create_credit_card
    address.regularize!
    PaymentProcessing.credit_card(card_type, address.first_name, address.last_name, card_number,
                                  card_expiration_month, card_expiration_year, card_verification_number)
  end

  def calculate_processing_fee
    effective_date = created_at || order&.created_at
    if effective_date && effective_date > Date.parse('16-07-2021')
      amount > 0 ? (0.30 + (amount * 0.035)).round(2) : 0
    else
      amount > 0 ? (0.22 + (amount * 0.04)).round(2) : 0
    end
  end

  def self.card_types
    @@credit_card_types ||= ActiveRecord::Validations::ClassMethods::DEFAULT_CREDIT_CARD_TYPES.values.sort - ['invalid'] + Rails.configuration.x.additional_card_types
  end

  protected

  def refuse_uncharged_save
    return unless awaiting_charge?

    errors.add(:base, 'cannot be saved before the card is charged')
    throw :abort
  end

  def charge_amount
    (amount * 100.0).to_i
  end

  def cents(dollars)
    (dollars * 100).round.to_i
  end

  # The one place the gateway refund is called, for both full and partial
  # refunds. +cents+ is refunded against this payment's Stripe reference.
  # The metadata marks the refund as the app's own, so the charge.refunded
  # webhook (StripeRefundRecorder) never books it a second time.
  def refund_to_card!(cents, note: nil, idempotency_key: nil)
    options = { note: note, metadata: refund_metadata }
    options[:idempotency_key] = idempotency_key if idempotency_key.present?
    PaymentProcessing.gateway.refund(cents, transaction_id || confirmation_code, options)
  end

  def refund_metadata
    { source: REFUND_SOURCE, order_id: order_id, payment_id: id }
  end

  # The Stripe refund id (re_...) of a successful gateway refund. Nil on a
  # failure, and for BogusGateway, whose references are not Stripe ids.
  def refund_id_from(response)
    return unless response.success?

    reference = response.authorization.to_s
    reference if reference.start_with?(STRIPE_REFUND_ID_PREFIX)
  end

  def get_stripe_refund_amount
    # Query Stripe to get the actual refund amount for this charge
    charge_id = transaction_id || confirmation_code

    begin
      Rails.logger.info("Retrieving refund info from Stripe for charge: #{charge_id}")

      # Stripe charge IDs start with 'ch_', payment intent IDs start with 'pi_'
      if charge_id.to_s.start_with?('pi_')
        # For payment intents, we need to get the charge from the payment intent
        Rails.logger.info('Charge ID is a payment intent, retrieving associated charge')
        payment_intent = Stripe::PaymentIntent.retrieve(charge_id)
        charge_id = payment_intent.charges.data.first&.id

        if charge_id.nil?
          Rails.logger.error("No charge found for payment intent #{transaction_id || confirmation_code}")
          return nil
        end
        Rails.logger.info("Found charge #{charge_id} from payment intent")
      end

      charge = Stripe::Charge.retrieve(charge_id)
      Rails.logger.info("Retrieved charge #{charge_id}: refunded=#{charge.refunded}, amount_refunded=#{charge.amount_refunded}, amount=#{charge.amount}")

      # Check if charge has been refunded
      if charge.refunded
        # Return the total amount refunded (in cents)
        Rails.logger.info("Charge has been refunded: #{charge.amount_refunded} cents")
        charge.amount_refunded
      elsif charge.amount_refunded && charge.amount_refunded > 0
        # Partially refunded
        Rails.logger.info("Charge has been partially refunded: #{charge.amount_refunded} cents")
        charge.amount_refunded
      else
        Rails.logger.error("Stripe charge #{charge_id} is not marked as refunded (refunded=#{charge.refunded}, amount_refunded=#{charge.amount_refunded})")
        Rails.logger.error("Full charge data: #{charge.to_hash.inspect}")
        nil
      end
    rescue Stripe::InvalidRequestError => e
      Rails.logger.error("Failed to retrieve Stripe charge #{charge_id}: #{e.message}")
      Rails.logger.error("Backtrace: #{e.backtrace.first(5).join("\n")}")
      nil
    rescue StandardError => e
      Rails.logger.error("Unexpected error retrieving Stripe refund amount for #{charge_id}: #{e.class.name}: #{e.message}")
      Rails.logger.error("Backtrace: #{e.backtrace.first(5).join("\n")}")
      nil
    end
  end

  private

  def get_purchase_options
    {
      order_id: id,
      ip: 'The IP address of the customer making the purchase',
      customer: 'The name, customer number, or other information that identifies the customer',
      invoice: 'The invoice number',
      merchant: 'The name or description of the merchant offering the product',
      description: 'A description of the transaction',
      email: email,
      billing_address: {
        name: full_name,
        address1: billing_address_line1,
        address2: billing_address_line2,
        city: billing_address_city,
        state: billing_address_state,
        country: 'US',
        zip: billing_address_zipcode
      },
      shipping_address: {
        name: full_name,
        address1: billing_address_line1,
        address2: billing_address_line2,
        city: billing_address_city,
        state: billing_address_state,
        country: 'US',
        zip: billing_address_zipcode
      }
    }
  end
end
