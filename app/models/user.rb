class User < ApplicationRecord
  has_and_belongs_to_many :theaters # , :as => :owned_theaters
  has_many :file_stores, inverse_of: :user
  validates :email, presence: true
  validates :email, uniqueness: true
  # proxy ability queries to user objects
  delegate :can?, :cannot?, :to => :ability
  validates :email,
            format: {
              with: /@/,
              message: "should look like an email address."
            },
            length: { maximum: 100 },
            uniqueness: {
              case_sensitive: false,
              if: :will_save_change_to_email?
            }
  ROLES = (
  ADMIN, BOXOFFICE, THEATERUSER = "Administrator", "Box Office", "Producer"
)

  STATUSES = (
  ACTIVE, INACTIVE =
    'Active', 'Inactive')

  # DeactivateIdleUsers marks an account Inactive after this long unused, and
  # emails its owner this long beforehand.
  INACTIVITY_LIMIT = 12.months
  INACTIVITY_WARNING_PERIOD = 1.month

  acts_as_authentic do |c|
    c.logged_in_timeout = 6.hours
    c.transition_from_crypto_providers = [Authlogic::CryptoProviders::Sha512]
    c.crypto_provider = Authlogic::CryptoProviders::SCrypt
  end

  before_validation :set_defaults, :on => :create
  before_save :cancel_pending_deactivation
  after_initialize :init

  # Accounts DeactivateIdleUsers may act on. Administrators are exempt, so the
  # house can never lose its last one. status is nullable; a blank one reads
  # as Active (see init).
  scope :can_expire, -> { where(status: [ACTIVE, '', nil], is_administrator: false) }

  # Neither signed in nor used since the time given. An account never signed
  # in to counts from its creation.
  scope :idle_since, lambda { |time|
    %i[current_login_at last_request_at created_at].inject(all) do |users, column|
      users.where(column => [nil, ..time])
    end
  }

  scope :due_for_inactivity_warning, lambda {
    can_expire.where(deactivates_on: nil)
              .idle_since((INACTIVITY_LIMIT - INACTIVITY_WARNING_PERIOD).ago)
  }

  scope :due_for_deactivation, -> { can_expire.where(deactivates_on: ..Date.current) }

  def init
    self.status = User::ACTIVE if status.blank?
  end

  def inactive?
    status == INACTIVE
  end

  def theater_ids
    theaters.map { |t| t.id.to_i }
  end

  def allowed_theaters
    if is_theater_user?
      theaters
    else
      Theater.where(status: Theater::ACTIVE)
    end
  end

  def allowed_productions
    Production.where(theater: allowed_theaters)
  end

  def set_defaults
    self.is_administrator = false if is_administrator.nil?
    self.is_box_office_user = false if is_box_office_user.nil?
  end

  def is_theater_user?
    !is_administrator? && !is_box_office_user?
  end

  def is_resident?
    is_theater_user? && theaters.map { |t| t.theater_class }.include?(Theater::RESIDENT)
  end

  def username
    email
  end

  def role_symbols
    roles = []
    roles += [:admin] if is_administrator?
    roles += [:box_office] if is_box_office_user?
    roles += [:theater_user] if is_theater_user?
    roles
  end

  # Single-value permission tier, mirroring Ability's cascade: producers return
  # first, then box office, then admin. A user with BOTH booleans set reports as
  # Box Office, because is_theater_user? is !admin && !box_office, so Ability
  # hits `return if user.is_box_office_user?` (ability.rb:121) before reaching
  # the admin grants -- box office silently shadows administrator. Derived, not
  # the dead users.role column.
  def permission_level
    return THEATERUSER if is_theater_user?
    return BOXOFFICE if is_box_office_user?

    ADMIN
  end

  def allowed_tags(tags)
    allowed = []
    if is_theater_user?
      ids = theater_ids
      allowed = tags.select { |t| ids.include?(t.theater_id) }
    else
      allowed += tags
    end
    allowed
  end

  # cancancan delegator for testing privileges in non-controllers

  def ability
    @ability ||= Ability.new(self)
  end

  private

  # Any use of the account (Authlogic saves these columns on sign-in and on
  # each request), or a change to its status or administrator flag, voids an
  # earlier warning. A reactivated or demoted account that is still idle is
  # warned afresh.
  def cancel_pending_deactivation
    return unless will_save_change_to_current_login_at? || will_save_change_to_last_request_at? ||
                  will_save_change_to_status? || will_save_change_to_is_administrator?

    self.deactivates_on = nil
  end
end
