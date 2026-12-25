class Order < ApplicationRecord
  include Admin::ReportsHelper
  include ActionView::Helpers::NumberHelper
  include EmailValidatable
  # The pre-charge checks of transition_processing_to_processed!.
  include ChargeAfterChecks
  # refund_blockers, and what Order#refund! returns.
  include RefundEligibility
  # The box office review flag (e.g. after a refund made in Stripe).
  include ReviewFlaggable

  # Associations
  belongs_to :theater, required: false, inverse_of: :orders
  belongs_to :performance, required: false, inverse_of: :orders
  # A donation records the production it was added to (checkout or convert-to-donation); ticket orders answer through their performance.
  belongs_to :production, optional: true

  belongs_to :payment_type, required: false
  belongs_to :address, inverse_of: :orders
  validates :address, presence: true

  # Validates marketing source format if it's not one of the standard referrals
  validates :marketing_source,
            format: { with: /\A[a-zA-Z0-9_\s\/-]*\z/, message: "can only contain letters, numbers, spaces, forward slashes, underscores and hyphens" }, allow_blank: true
  validate :validate_marketing_source

  belongs_to :recipient_address, class_name: 'Address', required: false,
                                 inverse_of: :orders_as_recipient

  # Payments are read oldest first, by id (.first/.last are the lowest and
  # highest id). Payment itself has no default order; a grouped query through
  # this association needs .reorder(nil) (or Payment.where(order_id:)).
  has_many :payments, -> { order(:id) }, inverse_of: :order
  has_many :tasks, class_name: 'OrderTask', dependent: :destroy, inverse_of: :order
  has_many :seats, foreign_key: :order_uuid, primary_key: :uuid, class_name: 'SeatAssignment', inverse_of: :order
  has_one :special_offer_line_item, inverse_of: :order
  has_many :service_line_items, dependent: :destroy, inverse_of: :order
  has_many :adjustment_line_items, dependent: :destroy, inverse_of: :order

  accepts_nested_attributes_for :address
  accepts_nested_attributes_for :tasks, allow_destroy: true
  accepts_nested_attributes_for :payments, :address
  accepts_nested_attributes_for :special_offer_line_item,
                                :service_line_items,
                                :allow_destroy => true

  # Attribute accessors
  #
  # :box_office_sale marks orders created/fulfilled through the admin box-office
  # UI so entitlement caps (e.g. the festival advance cap) can be bypassed on the
  # day of performance. Never persisted; web orders leave it falsy.
  # :door_sale is legacy/unused (verified dead) and retained only to avoid churn.
  # Note :flex_pass_code is deliberately absent -- it is a real column. A held
  # order has no FlexPassPayment yet, so the code is the only thing tying it to
  # its pass, and it has to survive until FinalizeSeasonSeating releases it.
  attr_accessor :special_offer_code, :door_sale, :box_office_sale, :additional_donation, :additional_donation_for_other,
                :email_confirmation, :add_to_email_list, :do_not_create_tasks, :give_gift_on_month, :give_gift_on_day,
                :credit_card_number, :credit_card_type, :credit_card_expiration_year, :credit_card_expiration_month,
                :credit_card_verification_number, :credit_card_confirmation_code, :credit_card_swipe,
                :member_code, :check_number

  # True only when staff who may confirm a credit card are placing the order (the
  # admin order controllers): a manual authorization code then stands in for the
  # gateway charge (CreditCardPayment#process!). Never persisted.
  attr_accessor :manual_authorization_allowed

  # Constants
  ORDER_STATUSES = (
  HOLD, NEW, PROCESSING, PROCESSED, REFUNDED, EXCHANGED, EXCHANGING, RELEASING, FULFILLED, CANCELED, UNCLAIMED, SPLIT =
    "Hold", "New", "Processing", "Processed", "Refunded", "Exchanged", "Exchanging", "Releasing", "Fulfilled",
"Canceled", "Unclaimed", "Split").freeze

  # Seat-inventory vocabulary. Two distinct concepts that are easy to confuse:
  #
  #   * ON HOLD  -> only the box-office HOLD status. These are seats a clerk has
  #     parked for a patron who has not paid. Reported as HouseCount#held_seats
  #     ("heads on hold"). Consumed by HouseCount#calculate_held_seats.
  #
  #   * OCCUPYING -> every status that ties up a seat so it is no longer sellable:
  #     a hold, an in-progress checkout (NEW/PROCESSING), a completed sale
  #     (PROCESSED/FULFILLED), or a seat mid-exchange/mid-release. Consumed by
  #     Performance#seats_held / #number_of_seats_left to decide availability.
  #
  # SEAT_OCCUPYING_STATUSES and ON_HOLD_STATUSES are the preferred, self-describing
  # names; HELD_STATUSES / HOLDING_SEAT_STATUSES are retained as the original
  # names so existing call sites keep working unchanged.
  HELD_STATUSES = [Order::HOLD].freeze

  # Seats a general admission production's capacity must always cover: box
  # office holds and sold tickets (see ProductionCapacityFloor). Narrower than
  # SEAT_OCCUPYING_STATUSES, which also counts transient checkouts and exchanges.
  CAPACITY_COMMITTED_STATUSES = [Order::HOLD, Order::PROCESSED, Order::FULFILLED].freeze

  HOLDING_SEAT_STATUSES = [HOLD, NEW, PROCESSING, PROCESSED, EXCHANGING, RELEASING, FULFILLED].freeze

  # Documented aliases for the two status sets above. Same frozen arrays, clearer
  # names. New code should prefer these.
  ON_HOLD_STATUSES = HELD_STATUSES                 # box-office holds only
  SEAT_OCCUPYING_STATUSES = HOLDING_SEAT_STATUSES  # everything that occupies a seat

  # Statuses that tie up a unit from a ResourcedTicketClass device pool (e.g. an
  # assistive captioning tablet). Same as SEAT_OCCUPYING_STATUSES minus
  # RELEASING, and the omission is deliberate: an exchange must not double-count
  # the device it is moving, or a same-pool exchange would be impossible at
  # exactly-full capacity. Note that no Order is currently ever PERSISTED as
  # RELEASING (TicketOrder#begin_exchange! assigns it in memory only, and the
  # source row goes PROCESSED -> EXCHANGED on disk), so the working exemption is
  # ResourcedStockValidatable#pool_exempt_orders excluding the exchange source;
  # RELEASING's absence here is defense in depth should it ever be persisted.
  RESOURCE_OCCUPYING_STATUSES = [HOLD, NEW, PROCESSING, PROCESSED, EXCHANGING, FULFILLED].freeze

  TRANSITORY_STATUSES = [NEW, PROCESSING].freeze

  UNPROCESSED_STATUSES = (TRANSITORY_STATUSES + [HOLD]).freeze

  ATTENDING_STATUSES = [PROCESSED, FULFILLED].freeze

  SETTLED_STATUSES = [PROCESSED, FULFILLED, UNCLAIMED, REFUNDED, EXCHANGED].freeze

  FINALIZED_STATUSES = (ATTENDING_STATUSES + [UNCLAIMED]).freeze

  RETURNED_STATUSES = [UNCLAIMED, REFUNDED, EXCHANGED].freeze

  REFERRALS = [
    "Email", "Mail", "Cast/Staff/Production Team", "Review/Feature", "Radio", "Newspaper Ad", "Facebook", "Twitter", "Word of Mouth", "Attended previous production", "Other"
  ].freeze

  # Order statuses that are considered transitory
  audited

  # Callbacks
  after_initialize :set_uuid_on_create
  before_validation :cascade_address_to_nested_items, :associate_service_line_items, :set_defaults
  before_validation :create_recipient_address, if: :gift?
  after_validation :prevent_status_rollbacks
  before_save :ensure_address_exists
  before_save :cancel_pending_tasks, if: :newly_canceled?
  # balanced_transaction? is checked only on the move into PROCESSED, before the
  # charge (ChargeAfterChecks#ready_to_charge?). It is deliberately not a save
  # callback: re-saving an already PROCESSED order must never be blocked by it.
  # prepend: runs before the dependent: :destroy callbacks, so nothing is
  # deleted first for an order that must be kept.
  before_destroy :check_for_settled_payments, prepend: true

  after_save :set_tasks_after_save

  # Validations
  validates :status, inclusion: { :in => ORDER_STATUSES, :if => :status_is_provided? }
  validates :address, presence: true
  validates_associated :address, unless: :new?
  validates_associated :payments,
                       :special_offer_line_item
  validates :hold_under, not_email: true

  # Custom Validations
  validate :validate_membership_payments, if: [:processed?]

  # Custom validation method
  def validate_membership_payments
    membership_payments.each { |p| p.membership.verify_applicable_for(self) }
  end

  def validate_marketing_source
    return if marketing_source.blank?
    return if REFERRALS.include?(marketing_source)

    # If it's not a standard referral, ensure it's not too long for the database
    return unless marketing_source.length > 255
      errors.add(:marketing_source, "is too long (maximum is 255 characters)")
    
  end

  # scopes
  scope :transitory, lambda {
    where(status: Order::TRANSITORY_STATUSES)
  }

  scope :settled, lambda {
    where(status: Order::SETTLED_STATUSES)
  }

  scope :attending, lambda {
    where(status: Order::ATTENDING_STATUSES)
  }

  scope :paid, lambda {
    where(status: Order::FINALIZED_STATUSES)
  }

  scope :finalized, lambda {
    where(status: Order::FINALIZED_STATUSES)
  }

  # implementation

  # Payment and total utility methods

  # total recorded revenue collected by box office
  def total_collected
    sum_payments = payments.reported_as_sales_collected.sum(:amount)
    CurrencyUtils.float_to_currency_decimal(sum_payments)
  end

  # total recorded revenue for the order
  def total_revenue
    Rails.logger.warn "Deprecated method 'total_revenue' called from #{caller.join("\n")}"
    total_paid
  end

  # returns the total amount, regardless of reporting status
  def total_paid
    sum_payments = payments.loaded? ? payments.to_a.sum(&:amount) : payments.sum(:amount)
    CurrencyUtils.float_to_currency_decimal(sum_payments)
  end

  # total amount due from existing line items (not necessarily paid)
  def total_due
    line_items_sum = all_line_items.to_a.sum(&:total)
    line_items_sum < 0 ? BigDecimal('0') : CurrencyUtils.float_to_currency_decimal(line_items_sum)
  end

  def total_override_payments
    sum = payments.override_payments_only.sum(:amount)
    CurrencyUtils.float_to_currency_decimal(sum)
  end

  # returns the total payments visible to the customer, negative payment offsets
  # are never visible
  def customer_visible_total
    total = payments.to_a.sum { |payment| payment.customer_visible_amount }
    (total.nil? || total < 0) ? BigDecimal('0') : CurrencyUtils.float_to_currency_decimal(total)
  end

  # returns the actual total of the order by either total payments made (if there are any payments),
  # or the line items as a fallback
  def total
    a = payments.empty? ? total_due : total_paid
    a < 0 ? BigDecimal('0') : a
  end

  def processing_fee
    if payments.loaded?
      CurrencyUtils.float_to_currency_decimal(payments.to_a.sum { |p| p.processing_fee || p.calculate_processing_fee })
    else
      CurrencyUtils.float_to_currency_decimal(payments.sum(:processing_fee))
    end
  end

  def membership_payments
    payments.grep(MembershipPayment)
  end

  def flex_pass_payments
    payments.grep(FlexPassPayment)
  end

  def exchangeable?
    false
  end

  def exchanging?
    status.eql?(Order::EXCHANGING)
  end

  def holdable?
    false
  end

  def holding_seats?
    false
  end

  def fulfillable?
    status.eql?(Order::PROCESSED) || status == Order::UNCLAIMED
  end

  def fulfilled?
    status.eql?(Order::FULFILLED)
  end

  def refunded?
    status.eql?(Order::REFUNDED)
  end

  def printable?
    false
  end

  def contains_exchangeable_tickets?
    false
  end

  def new?
    status.eql?(Order::NEW)
  end

  def refundable?
    exchangeable?
  end

  def addresses
    [address]
  end

  def display_code()
    '???'
  end

  def seat_assignments_complete?
    true
  end

  def number_of_tickets
    0
  end

  def ticketing_fee
    CurrencyUtils.float_to_currency_decimal(service_line_items.to_a.sum { |li| li.facility_fee })
  end

  delegate :valid_payment_types_for, to: :PaymentType

  def show_confirmation_for?(current_user)
    current_user && (current_user.is_administrator? || current_user.is_box_office_user?)
  end

  def processing?
    status.eql?(PROCESSING)
  end

  def editable?
    [HOLD, NEW, PROCESSING, nil].include? status
  end

  def finalized?
    FINALIZED_STATUSES.include? status
  end

  def paid?
    finalized?
  end

  def unsettled?
    !settled?
  end

  def settled?
    SETTLED_STATUSES.include? status
  end

  def processed?
    status == PROCESSED
  end

  def returned?
    RETURNED_STATUSES.include? status
  end

  def unclaimed?
    status == UNCLAIMED
  end

  def attended?
    self.ATTENDING_STATUSES.include? status
  end

  def paid_with_currency?
    payment_type.is_a? CurrencyPaymentType
  end

  def paid_with_external?
    payment_type.is_a? ExternalPaymentType
  end

  def paid_with_flexpass?
    payment_type.is_a?(FlexPassPaymentType) && !flex_pass_payments.empty?
  end

  def paid_with_membership?
    !membership_payments.empty?
  end

  def paid_with_pass?
    paid_with_flexpass? || paid_with_membership?
  end

  def paid_with_flexpass
    if flex_pass_payments.empty?
      FlexPass.find_by_code(flex_pass_code)
    else
      FlexPass.find(flex_pass_payments.first.flex_pass_id)
    end
  end

  def using_credit_card?
    payment_type.is_a?(CreditCardPaymentType) && total > 0
  end

  def held?
    status == HOLD
  end

  def special_offer_code_used
    special_offer_line_item.nil? ? '' : special_offer_line_item.special_offer.code
  end

  def regularize_credit_card_expiration
    self.credit_card_expiration_year = Order.fix_expiration_year(credit_card_expiration_year)
    return if credit_card_expiration_year.blank? || credit_card_expiration_year.length > 2
      self.credit_card_expiration_year = "20" + credit_card_expiration_year
    
  end

  def refund!
    # Read before the status flips to REFUNDED: checking fulfilled? after that
    # line (as this did from 2022-09 to 2026-09) is always false, so the
    # box-office alert for a refunded fulfilled order was never queued.
    was_fulfilled = fulfilled?
    Order.transaction do
      # Callers check refund_blockers first; this catches a second submission
      # or an exchange begun since.
      blockers = locked_refund_blockers
      raise RefundNotAllowed, blockers.to_sentence if blockers.any?

      refund_payments!(notes)
      all_line_items.each { |li| refund_line_items (li.refund!) if li.respond_to? :refund! }
      self.status = REFUNDED
      create_notify_refund_task if was_fulfilled
      save!
    end
  end

  def unclaimed!
    self.status = UNCLAIMED
    save!
  end

  def cancel!
    if !payments.reject { |p| p.can_cancel? }.empty?
      errors.add(:error, "Cannot cancel orders with payments")
      false
    else
      allow_deletion!
      destroy
      true
    end
  end

  def allow_deletion!
    @allow_destroy = true
  end

  def allow_deletion?
    @allow_destroy || false
  end

  # Adds an uncharged payment to this order's payments without saving it
  # (payments << would save it at once on a persisted order), so it is
  # validated with the order and saved by the order's save!.
  def build_proper_payment_in_amount_of(amount, payment_options = {})
    new_payment = payment_type.build_uncharged_payment(amount, self, payment_options)
    association(:payments).add_to_target(new_payment)
    new_payment
  end

  # The charge for a payment from #build_proper_payment_in_amount_of. The
  # payment is tracked before the gateway call, so a charge whose own save
  # then fails is still refunded by #reversing_charges_on_failure.
  def charge_proper_payment!(payment)
    charged_payments << payment
    payment_type.charge!(payment, self)
  end

  def set_email_confirmation
    # now = DateTime.now
    # if !self.performance.nil? && (self.performance.performance_date > Date.current || (self.performance.performance_date == Date.current && self.performance.performance_time > Time.now - (60*60)))
    self.email_confirmation = 1
    # end
  end

  def update_special_offer_line_item_from_code!
    return if special_offer_code.blank? || !paid_with_currency?
      special_offer = SpecialOffer.find_by_order(self)
      if special_offer.nil?
        raise RuntimeError, "Unknown or inapplicable special offer code \"#{special_offer_code}\""
      elsif special_offer_line_item.nil?
        build_special_offer_line_item(:special_offer => special_offer)
        else
          special_offer_line_item.special_offer = special_offer
      end
    
  end

  def description
    "Unknown"
  end

  def to_s
    "Unknown Order"
  end

  def self.visible_order_for_theater_user(user)
    if user.is_theater_user?
      includes(performance: :production).where(
        "(productions.theater_id in (:theater_ids)) OR orders.id in (select orders.id from orders, line_items, flex_pass_offers where line_items.order_id = orders.id and orders.type = 'FlexPassOrder' and line_items.flex_pass_offer_id = flex_pass_offers.id and flex_pass_offers.theater_id in (:theater_ids))", theater_ids: user.theater_ids
      ).references(:productions)
    else
      where('1=1')
    end
  end

  def associated_theater_id
    nil
  end

  def sf
    if sf_object.nil?
      self.sf_object = SalesforceData::Event.find_by_stagemgr_order_id__c(id.to_s)
      if sf_object.nil?
        self.sf_last_sync_at = nil
        sync_to_salesforce!
      end
    end
    sf_object
  end

  # Transitions the order to the specified status.
  #
  # The method reflects a sequence of transitions, moving from one status
  # to another  in a predefined workflow. Each transition may involve specific
  # actions that need to be performed, such as sending notifications, updating
  # timestamps, or performing validations.
  #
  # @param new_status [Symbol] The desired status to transition to.
  # @raise [RuntimeError] If the transition is not allowed or fails.
  # @return [Boolean] True if the transition succeeds, false otherwise.
  #
  # @example Transition an order to :processed
  #   order = Order.find(1)
  #   order.transition_to!(Order::PROCESSED)
  #
  # Note: The method assumes that there is a logical sequence of statuses
  # and that each individual transition method
  # (e.g., transition_new_to_processing! followed by transition_processing_to_processed!)
  # is defined to handle the specific logic required to move from one status to
  # the next in the sequence.

  def transition_to!(new_status)
    snapshot_before_transition
    Order.transaction do
      old_status = status
      send :"transition_#{status.underscore}_to_#{new_status.underscore}!"

      # Skip validation for TicketOrder transitioning to FULFILLED (asynchronous printing)
      # The status will be updated to FULFILLED by PrintBatchJob after successful printing
      unless status == new_status || (is_a?(TicketOrder) && new_status == Order::FULFILLED)
        raise "Transition from #{old_status} to #{new_status} unsuccessful. Current status is #{status}."
      end
    rescue StandardError => e
      Rails.logger.error "Order #{id} could not transition from #{old_status} to #{new_status}:"
      Rails.logger.error "   #{e}"
      Rails.logger.debug e.backtrace.join("\n")
      self.status = old_status
      self.id = nil if status.eql?(Order::NEW)
      restore_snapshot_after_failed_transition
      raise e
    end
    self
  ensure
    discard_transition_snapshot
  end

  def status_display
    case status
    when HOLD
      "Held"
    else
      status
    end
  end

  def transitory?
    TRANSITORY_STATUSES.include? status
  end

  def in_multi_transactional_state?
    status.eql?(Order::PROCESSING)
  end

  # All statuses that can be considered as "reserved" by a purchase
  # (used for determining flex pass availability for limited-by-production flex passes)
  #
  def self.non_reserving_statuses
    [Order::REFUNDED] + Order::UNPROCESSED_STATUSES
  end

  def unprocessed?
    UNPROCESSED_STATUSES.include? status
  end

  def self.delete_unprocessed_orders
    orders = Order.transitory.where("updated_at < :window and type != 'MembershipOrder'",
                                    { :window => Time.now - 20.minutes })
    orders.each { |order| destroy_unprocessed_order(order) }

    orders = Order.transitory.where("updated_at < :window and type = 'MembershipOrder'",
                                    { :window => Time.now - 8.hours })
    orders.each { |order| destroy_unprocessed_order(order) }
  end

  def self.destroy_unprocessed_order(order)
    return if order.destroy

    Rails.logger.warn("Could not delete unprocessed order #{order.id}: #{order.errors.full_messages.to_sentence}")
  end
  private_class_method :destroy_unprocessed_order

  def self.fix_expiration_year(expiration_year)
    unless expiration_year.blank? || expiration_year.length > 2
      expiration_year = "20" + expiration_year
    end
    expiration_year
  end

  # Consolidates this order's address onto the address of record. Never
  # re-validates the whole order: the old update_from/save sequence silently
  # aborted whenever re-validation failed (e.g. ticket_stock_available on a
  # performance that sold down after purchase), leaving duplicates behind
  # with no signal. Returns true when the order ends the call pointing at
  # the address of record (including "nothing to merge"); raises on failure
  # so callers (LinkToAddressOfRecordTask) can retry.
  def link_to_address_of_record
    duplicate = address
    return true if duplicate.nil?

    if paid_with_membership? && !membership_payments.first.membership.membership_offer.timed?
      link_to_membership_owner(duplicate)
    else
      merge = duplicate.find_original
      return true if merge.nil? || merge.id == duplicate.id || duplicate.new_record?

      merge.merge_and_purge(duplicate)
      refresh_address_of_record(merge)
    end
    true
  end

  def last_processed_on
    payments.map { |p| p.processed_on }.max
  end

  def unique_line_items(reload_line_items = false)
    hack = []
    unless special_offer_line_item.nil?
      hack << special_offer_line_item
    end
    hack
  end

  def all_line_items
    result = []
    result << special_offer_line_item unless special_offer_line_item.nil?
    result += service_line_items
    result += adjustment_line_items
    result.reject { |r| r.nil? }
  end

  def cancel_pending_tasks
    tasks.select(&:uncompleted?).select(&:cancel_with_order?).each(&:cancel!)
  end

  private

  def ensure_address_exists
    return if Address.exists?(address_id)
      errors.add(:address_id, "is invalid or has been deleted")
      throw(:abort) # Prevents the record from being saved
    
  end

  def self.trg_row(buyer_type, season, description, address)
    [buyer_type, season, description, address.first_name, address.last_name, address.full_name, '', address.email,
     address.line1, address.line2, nil, address.city, address.state, address.zipcode, address.phone, address.id]
  end

  protected

  # transition_to! hooks for in-memory state a failed transition must put
  # back (status and id it restores itself). No-ops here; TicketOrder
  # restores its line items.
  def snapshot_before_transition; end

  def restore_snapshot_after_failed_transition; end

  def discard_transition_snapshot; end

  def balanced_transaction?
    li_total = total_due
    pay_total = total_paid
    return true if li_total.eql?(pay_total)

    errors.add(:status,
               "cannot be set to #{status} if the total ($#{li_total}) isn't countered by a payment (currently $#{pay_total}).")
    false
  end

  def status_is_provided?
    status.present?
  end

  # An order holding money that was actually taken must never be deleted.
  # Returning false does not halt a destroy since Rails 5; throw :abort does,
  # so destroy returns false and destroy! raises RecordNotDestroyed.
  def check_for_settled_payments
    paid_amt = total_paid || 0
    return if paid_amt <= 0 || payments.all?(&:can_cancel?)

    errors.add(:order, 'Cannot destroy orders with settled payments')
    throw :abort
  end

  def prevent_status_rollbacks
    return unless status_changed? && status_was.present?
    return unless unprocessed? && UNPROCESSED_STATUSES.exclude?(status_was)

    errors.add(:error, 'Cannot reprocess orders')
  end

  def refund_line_items(reversing_entries); end

  def cascade_address_to_nested_items
    # code here
  end

  def create_credit_card_payment(amount)
    new_payment = CreditCardPayment.new(
      :amount => amount,
      :address => address,
      :card_number => credit_card_number,
      :card_expiration_month => credit_card_expiration_month,
      :card_expiration_year => credit_card_expiration_year,
      :card_type => credit_card_type,
      :card_verification_number => credit_card_verification_number,
      :confirmation_code => credit_card_confirmation_code,
      :ip_address => ip_address
    )
    payments << new_payment
    new_payment.process!
  end

  def preset_line_items; end

  def transition_new_to_hold!(redirect_to = nil)
    self.status = Order::HOLD
    save!
    redirect_to
  end

  def transition_processed_to_processed!(redirect_to = nil)
    save!
    redirect_to
  end

  def transition_fulfilled_to_fulfilled!(redirect_to = nil)
    redirect_to
  end

  def transition_new_to_processed!(redirect_to = nil)
    transition_new_to_processing!(redirect_to)
    transition_processing_to_processed!(redirect_to)
  end

  def transition_new_to_processing!(redirect_to = nil)
    Order.transaction do
      self.status = Order::PROCESSING
      save!
      update_special_offer_line_item_from_code! if special_offer_code.present?
      save!
    end
    redirect_to
  end

  def transition_hold_to_processing!(redirect_to = nil)
    transition_new_to_processing!(redirect_to)
  end

  def transition_hold_to_processed!(redirect_to = nil)
    transition_new_to_processing!(redirect_to)
    transition_processing_to_processed!(redirect_to)
  end

  def transition_hold_to_hold!(redirect_to = nil)
    save!
    redirect_to
  end

  # Checks first, charge last, then persist.
  #   1. checks: validate while PROCESSING (ticket stock), settle the special
  #      offer and pass-suppressed fees so the total is final, build the
  #      payment uncharged, then run save!'s full PROCESSED validation plus the
  #      balance and seat-hold checks, and build any additional donation orders
  #   2. charge: the gateway call, the last step that can fail
  #   3. persist: save!, then each donation order (its own charge, isolated so
  #      a decline cannot undo the paid ticket order), then the offer redemption
  # If anything from the charge on raises, the charges already made are
  # refunded (#reversing_charges_on_failure) before the rollback surfaces.
  # A failed check restores PROCESSING, drops the unbuilt payment and returns
  # (transition_to! then raises with the errors on the order), as before.
  def transition_processing_to_processed!(redirect_to = nil)
    Order.transaction do
      next unless valid?

      settle_total_before_payment
      payment = build_proper_payment_in_amount_of(total)
      donations = checked_before_charge(payment)
      next if donations.nil?

      reversing_charges_on_failure do
        charge_proper_payment!(payment)
        set_email_confirmation
        save!
        process_additional_donation_orders(donations)
        special_offer_line_item.mark_redeemed unless special_offer_line_item.nil?
      end
    end
    redirect_to
  end

  def transition_unclaimed_to_fulfilled!(redirect_to = nil)
    transition_processed_to_fulfilled!(redirect_to)
  end

  def transition_hold_to_fulfilled!(redirect_to = nil)
    transition_hold_to_processed!(redirect_to)
    transition_processed_to_fulfilled!
  end

  def transition_processed_to_fulfilled!(redirect_to = nil)
    self.status = Order::FULFILLED
    save!
    redirect_to
  end

  # The orders the order lists show a user: every order for staff; for a
  # theater user the ticket and donation orders of their theaters, the same
  # orders they may open one at a time (see Ability). Pass and membership
  # orders are for staff even when they carry a theater.
  THEATER_USER_ORDER_TYPES = %w[TicketOrder DonationOrder].freeze

  def self.allowed_for(user)
    result = Order.all
    if user.is_theater_user?
      result = result.where(orders: { theater_id: user.theater_ids, type: THEATER_USER_ORDER_TYPES })
    end
    result
  end

  #
  # delete service items that are suppressed for pass payments
  #
  def remove_suppressed_service_items
    return unless payment_type.is_a? PassPaymentType
      service_line_items.select { |sli| sli.suppress_for_pass_payments? }.each { |sli| sli.destroy }
    
  end

  def create_recipient_address
    new_owner = Address.new(:full_name => recipient_name, :email => recipient_email).fold_into_original
    new_owner.save!
    self.recipient_address_id = new_owner.id
  end

  def set_defaults
    self.status ||= HOLD
    self.hold_under = address.full_name if hold_under.blank?
  end

  def create_mail_list_task
    return unless add_to_email_list == "1" && address.email.present?
      task = MyEmmaTask.new(:execute_at => Time.now + 5.minutes, order: self)
      task.save!
    
  end

  def create_address_of_record_task
    task = LinkToAddressOfRecordTask.new(order: self, execute_at: Time.now + 5.minutes)
    task.save!
  end

  def create_lgl_upsert_task
    return unless is_a?(DonationOrder) && Lgl.enabled?

    LglUpsertTask.create!(order: self, execute_at: Time.now + LglUpsertTask::LGL_DELAY)
  end

  # A replicated donation's refund is noted on its LGL gift. enqueue_in
  # rather than enqueue: this runs after_save, before the transaction commits.
  LGL_REFUND_NOTE_DELAY = 1.minute
  def enqueue_lgl_refund_note
    return unless is_a?(DonationOrder) && Lgl.enabled? && lgl_gift_id.present?

    Resque.enqueue_in(LGL_REFUND_NOTE_DELAY, LglReplicateDonationJob, id, LglReplicateDonationJob::REFUND_ACTION)
  end

  def create_receipt_task; end

  def create_transfer_ownership_task; end

  def create_notify_refund_task; end

  def newly_canceled?
    status_changed? && [UNCLAIMED, CANCELED, REFUNDED, EXCHANGED].include?(status)
  end

  def set_tasks_after_save
    if do_not_create_tasks.nil? && saved_change_to_status?
      case status
      when PROCESSED
        create_mail_list_task
        create_receipt_task
        create_transfer_ownership_task if gift?
        create_lgl_upsert_task
      when REFUNDED then enqueue_lgl_refund_note
      end
    end
    # do_not_create_tasks covers the address link too: a split order already
    # carries a copy of its source's LinkToAddressOfRecordTask.
    return unless do_not_create_tasks.nil? && saved_change_to_status? && status.eql?(Order::PROCESSED)

    create_address_of_record_task
  end

  def copy_payment_information(from_order)
    self.credit_card_number = from_order.credit_card_number
    self.credit_card_type = from_order.credit_card_type
    self.credit_card_expiration_year = from_order.credit_card_expiration_year
    self.credit_card_expiration_month = from_order.credit_card_expiration_month
    self.credit_card_confirmation_code = from_order.credit_card_confirmation_code
    self.manual_authorization_allowed = from_order.manual_authorization_allowed
    self.credit_card_verification_number = from_order.credit_card_verification_number
    self.flex_pass_code = from_order.flex_pass_code
    self.member_code = from_order.member_code
  end

  private

  # A membership-paid order links to the member's own address. When the buyer
  # record is a strict duplicate of the member, fold it in entirely; otherwise
  # the buyer may be a different person redeeming the member's card, so only
  # this order is re-pointed (never collapse the buyer's other history onto
  # the member). Blending the buyer's fields onto the owner via update_from
  # preserves the long-standing behavior of keeping the member's contact info
  # current with what was typed at checkout.
  def link_to_membership_owner(duplicate)
    owner = membership_payments.first.membership.address
    return if owner.nil? || duplicate.new_record? || owner.id == duplicate.id

    if duplicate.find_original == owner
      owner.merge_and_purge(duplicate)
    else
      owner.update_from(duplicate)
      owner.save!
      update_columns(address_id: owner.id) unless new_record?
      purge_if_unreferenced(duplicate)
    end
    refresh_address_of_record(owner)
  end

  def purge_if_unreferenced(record)
    return if record.orders.reload.any? || record.orders_as_recipient.reload.any? ||
              record.memberships.reload.any? || record.flex_passes.reload.any?

    record.destroy
  end

  # merge_and_purge / update_columns already re-pointed orders.address_id at
  # the database level; sync the in-memory association without dirtying the
  # order, so a later unrelated save doesn't re-validate a historic order
  # just to write an unchanged FK.
  def refresh_address_of_record(record_address)
    self.address = record_address
    clear_attribute_changes(%w[address_id])
  end

  def save_additional_donation_order(donation_amount, credit_to_theater = nil)
    build_additional_donation_order(donation_amount, credit_to_theater).transition_to!(Order::PROCESSED)
  end

  # A pass covers only tickets, so a pass-paid order's donation is charged to
  # the card entered with it (TicketOrder#donation_card_present) and carries
  # no pass code.
  def build_additional_donation_order(donation_amount, credit_to_theater = nil)
    pass_paid = payment_type.is_a?(PassPaymentType)
    donation = DonationOrder.new(:address => address, :status => Order::NEW,
                                 :payment_type => pass_paid ? CreditCardPaymentType.first! : payment_type)
    donation.copy_payment_information(self)
    donation.flex_pass_code = donation.member_code = nil if pass_paid
    donation.assign_attributes(campaign: performance.production.name, production_id: performance.production_id) unless performance.nil?
    donation.theater = credit_to_theater.nil? ? theater : credit_to_theater
    donation.donation_line_items.build(:amount => donation_amount)
    donation
  end

  protected # validation methods

  def set_uuid_on_create
    self.uuid ||= SecureRandom.uuid if new_record?
  end

  def cascade_address_to_nested_items
    # override as necessary in sub classes
  end

  # something about all the overloaded order/line items breaks the normal
  # pattern of << for service_line_item association
  # so we explicitly attach servie line items to the order
  def associate_service_line_items
    service_line_items.each { |sli| sli.order = self }
  end

  def set_defaults
    self.status ||= HOLD
    self.hold_under = address.full_name if hold_under.blank?
  end

  # NOTE: create_recipient_address is defined once, earlier in this class.
  # A second definition here used to shadow it and saved the new Address
  # BEFORE checking find_original, orphaning a duplicate record whenever
  # the recipient already existed.

  # NOTE: a dead duplicate of set_tasks_after_save named set_tasks_on_save
  # lived here from commit 517b2511 until 2026-08; nothing ever called it.

  private # these might be ghost methods...

  def payment_attributes
    { :credit_card_number => credit_card_number,
      :credit_card_type => credit_card_type,
      :credit_card_expiration_year => credit_card_expiration_year,
      :credit_card_expiration_month => credit_card_expiration_month,
      :credit_card_confirmation_code => credit_card_confirmation_code,
      :card_verification_number => credit_card_verification_number,
      :flex_pass_code => flex_pass_code,
      :ip_address => ip_address,
      :member_code => member_code,
      :check_number => check_number }
  end

  def time_to_hold_in_transition
    10.minutes
  end
end
