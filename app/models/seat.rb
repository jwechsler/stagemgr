class Seat < ApplicationRecord
  WHEELCHAIR = 'wheelchair'.freeze
  # A wheelchair position whose seat can be taken out; patrons see it as a
  # wheelchair seat, staff see the difference.
  REMOVABLE = 'removable'.freeze
  # Part of a wheelchair block: bookable with a wheelchair like the others,
  # but its block gives up a seat for it while the block is in use
  # (OverflowHold).
  OVERFLOW = 'overflow'.freeze
  FEATURES = [WHEELCHAIR, REMOVABLE, OVERFLOW].freeze
  # The two dedicated wheelchair positions, overflow excluded. Only the seat
  # map's block check needs the distinction: a block with an overflow seat
  # must also have one of these (SeatMap#overflow_blocks_without_wheelchair_seat).
  WHEELCHAIR_FEATURES = [WHEELCHAIR, REMOVABLE].freeze
  BLOCK_CODE_FORMAT = /\A[A-Z0-9]{1,4}\z/

  belongs_to :seat_map, inverse_of: :seats

  validates :location, :row, :seat_number, presence: true
  before_validation :normalize_zone, :normalize_feature, :normalize_block_code
  # prepend: must run before the seat_assignments dependent: :destroy cascade.
  before_destroy :verify_unassigned, prepend: true
  validates :location, uniqueness: { scope: [:seat_map_id] }
  # Zoned pricing: 1-2 chars of A-Z/0-9; the wildcard "*" is class-only and
  # deliberately rejected here. Defaulted (never blank) so a zoned map always
  # has a zone on every seat.
  validates :zone, presence: true,
                   format: { with: ZoneMatchable::SEAT_ZONE_FORMAT,
                             message: 'must be 1-2 characters A-Z or 0-9 ("*" is not allowed on seats)' }

  validates :feature, inclusion: { in: FEATURES, allow_nil: true,
                                   message: "must be one of #{FEATURES.join(', ')} (or blank)" }
  validates :block_code, format: { with: BLOCK_CODE_FORMAT, allow_nil: true,
                                   message: 'must be 1-4 characters A-Z or 0-9' }
  validates :block_code, presence: { message: 'is required on an overflow seat' }, if: :overflow?

  has_many :seat_assignments, dependent: :destroy, inverse_of: :seat

  # Adding or removing a seat changes SeatMap#capacity (seats.count), which is
  # the effective capacity of every production the map is assigned to. No
  # production or order row changes, so CalculateHouseCountsJob's sweep can
  # never see it; the refresh has to be queued from here. Geometry and zone
  # edits leave the seat count alone and are deliberately excluded.
  after_commit :queue_house_count_refresh, on: %i[create destroy]

  # True for any featured seat (wheelchair, removable or overflow): the seat
  # can be booked with a wheelchair and draws the wheelchair icon on a sales map.
  def accessible?
    FEATURES.include?(feature)
  end

  def overflow?
    feature == OVERFLOW
  end

  private

  def verify_unassigned
    return unless SeatAssignment.where(seat_id: id).where.not(order_uuid: [nil, '']).exists?

    errors.add(:base, "Seat #{location} has sold tickets and cannot be deleted.")
    throw(:abort)
  end

  def normalize_zone
    self.zone = zone.to_s.strip.upcase.presence || 'A'
  end

  def normalize_feature
    self.feature = feature.to_s.strip.downcase.presence
  end

  def normalize_block_code
    self.block_code = block_code.to_s.strip.upcase.presence
  end

  # One job per affected production. A bulk save from the seat map editor fires
  # this once per seat, but the job is a loner keyed on production_id, so the
  # repeats collapse into a single queued refresh per production.
  def queue_house_count_refresh
    return if seat_map_id.nil?

    Production.where(seat_map_id: seat_map_id).pluck(:id).each do |production_id|
      Resque.enqueue(RefreshProductionHouseCountsJob, production_id)
    end
  end
end
