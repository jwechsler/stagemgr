# A physical building. Its venues (the spaces inside it) share its address,
# where tickets wait for pickup, when doors open, and the visit information
# blocks patrons are sent. The one location flagged +home+ is the house's own
# building; TheaterInfo reads its address and pickup facts from it.
class Location < ApplicationRecord
  include TextSanitizable

  before_validation :scrub_string_attributes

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

  private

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
