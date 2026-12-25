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

  # The choices on the user form's Role drop-down, label => permission level.
  ROLE_CHOICES = { 'Theater user' => THEATERUSER, 'Box office user' => BOXOFFICE, 'Administrator' => ADMIN }.freeze

  validate :one_role_flag_only, if: :role_flags_changed?
  validate :permission_level_known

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

  # A theater user counts as resident, which is what lets them take patron
  # email addresses away in exports, through an active theater that is a
  # resident company, a co-producer or the default theater. An inactive theater
  # never counts.
  def is_resident?
    is_theater_user? && theaters.any?(&:confers_resident_status?)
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

  # The user's one role, and the only place it is worked out from the two flag
  # columns: Ability and the user form both read it. A record may carry one
  # flag at most (see one_role_flag_only); a record that somehow carries both
  # reads as Box Office. Derived, not the unused users.role column.
  def permission_level
    return THEATERUSER if is_theater_user?
    return BOXOFFICE if is_box_office_user?

    ADMIN
  end

  # Sets the role by writing both flag columns together, so one is always
  # cleared when the other is set. An unknown value leaves the flags alone and
  # makes the record invalid.
  def permission_level=(value)
    @unknown_permission_level = ROLES.exclude?(value)
    return if @unknown_permission_level

    self.is_administrator = value == ADMIN
    self.is_box_office_user = value == BOXOFFICE
  end

  # The tags this user sees and edits: staff, every tag; a theater user, the
  # tags of their own theaters, less the staff-only labels (see
  # AddressTag::STAFF_ONLY_LABELS).
  def allowed_tags(tags)
    return tags.to_a unless is_theater_user?

    ids = theater_ids
    tags.select { |t| ids.include?(t.theater_id) && !t.staff_only? }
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

  def role_flags_changed?
    will_save_change_to_is_administrator? || will_save_change_to_is_box_office_user?
  end

  # Checked only when a flag changes, so a record saved for another reason
  # (a login updates its counters) is never held up by it.
  def one_role_flag_only
    return unless is_administrator? && is_box_office_user?

    errors.add(:permission_level, 'must be one role: a user cannot be both Administrator and Box Office')
  end

  def permission_level_known
    errors.add(:permission_level, 'is not a role') if @unknown_permission_level
  end
end
