# A physical building. Its venues (the spaces inside it) share its address,
# where tickets wait for pickup, when doors open, and the visit information
# blocks patrons are sent. The one location flagged +home+ is the house's own
# building; TheaterInfo reads its address and pickup facts from it.
class Location < ApplicationRecord
  include TextSanitizable

  # First words whose case follows where the name appears (see name_in_sentence).
  LEADING_ARTICLES = %w[a an the].freeze

  before_validation :scrub_string_attributes
  before_validation :normalize_ticket_printer

  has_many :venues, dependent: :restrict_with_error
  has_many :visit_blocks, -> { order(:position, :id) }, dependent: :destroy, inverse_of: :location

  validates :name, presence: true, uniqueness: { case_sensitive: false }
  validates :pickup_point, presence: true
  validates :doors_open_minutes_before, numericality: { only_integer: true, greater_than_or_equal_to: 0 },
                                        allow_nil: true
  validate :home_not_cleared, on: :update

  # Runs inside the save transaction, so a failed save rolls the old home back.
  after_save :clear_other_homes, if: -> { home? && saved_change_to_home? }

  # The house's own building, or nil before one is set up.
  def self.home
    find_by(home: true)
  end

  # "1229 W Belmont, Chicago, IL 60657", or nil when neither half is set.
  def full_address
    TheaterInfo.join_address(street_address, city_state_zip)
  end

  def to_s
    name
  end

  # The name as it reads mid-sentence: a leading article is lower-cased
  # ("About your visit to the Annex"). The rest of the name is left as stored.
  def name_in_sentence
    with_leading_article(&:downcase)
  end

  # The name as it reads alone or at the start of a sentence: a leading
  # article is capitalised ("The Annex is located at ...").
  def standalone_name
    with_leading_article(&:capitalize)
  end

  # True when other_name is this location's name once whitespace, case and a
  # leading article are ignored ("The Annex" is named like "annex"). Lets a
  # caller skip repeating a company name that is also the location's name.
  # A blank other_name never matches.
  def named_like?(other_name)
    return false if other_name.blank? || name.blank?

    comparable_name(name) == comparable_name(other_name)
  end

  private

  # A blank handle means the default printer, stored as nil. Any other handle
  # is kept as given, even one this environment's config/ticket_print.yml does
  # not define: a production data pull must stay saveable here.
  def normalize_ticket_printer
    self.ticket_printer = ticket_printer.to_s.strip.presence
  end

  # Name for comparison: stripped, down-cased, without a leading article.
  def comparable_name(text)
    first_word, rest = text.strip.downcase.split(/\s+/, 2)
    LEADING_ARTICLES.include?(first_word) && rest ? rest.strip : text.strip.downcase
  end

  # Rewrites the first word of the name with the block when that word is an
  # article; any other name comes back unchanged.
  def with_leading_article
    return name if name.blank?

    first_word, rest = name.split(/(?=\s)/, 2)
    return name unless LEADING_ARTICLES.include?(first_word.downcase)

    "#{yield(first_word)}#{rest}"
  end

  # Ticking home on this location moves it here from any other.
  def clear_other_homes
    # update_all on purpose: skips home_not_cleared, which would block the move.
    Location.where(home: true).where.not(id: id).update_all(home: false, updated_at: Time.current)
  end

  # Unticking home would leave the install with no home location.
  def home_not_cleared
    return unless home_changed?(from: true, to: false)

    errors.add(:home, 'cannot be cleared; tick it on the location that should be home instead')
  end
end
