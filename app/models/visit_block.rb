# One block of visit information a location sends patrons: a titled markdown
# text, or the built-in seating policy. A block with no venues applies to every
# venue at its location; selecting venues limits it to those.
class VisitBlock < ApplicationRecord
  include TextSanitizable

  VISIT_BLOCK_KINDS = (
    TEXT, SEATING_POLICY = 'text', 'seating_policy'
  )

  VISIT_BLOCK_STATUSES = (
    ACTIVE, INACTIVE = 'Active', 'Inactive'
  )

  before_validation :scrub_string_attributes
  before_create :place_last

  belongs_to :location, inverse_of: :visit_blocks
  # A plain join with no attributes of its own, like the app's other venue
  # joins. Named explicitly: Rails would otherwise expect venues_visit_blocks.
  has_and_belongs_to_many :venues, join_table: 'visit_blocks_venues' # rubocop:disable Rails/HasAndBelongsToMany

  validates :kind, inclusion: { in: VISIT_BLOCK_KINDS }
  validates :status, inclusion: { in: VISIT_BLOCK_STATUSES }
  validates :title, presence: true
  validates :body, presence: true, if: :text?
  validate :venues_at_location

  scope :active, -> { where(status: ACTIVE) }

  # The active blocks a patron of +venue+ receives, in order: those of the
  # venue's location with no venues selected, or with +venue+ among them. One
  # query, however many blocks the location has.
  def self.for_venue(venue)
    active.where(location_id: venue.location_id)
          .where(<<~SQL.squish, venue_id: venue.id)
            NOT EXISTS (SELECT 1 FROM visit_blocks_venues vbv WHERE vbv.visit_block_id = visit_blocks.id)
            OR EXISTS (SELECT 1 FROM visit_blocks_venues vbv
                       WHERE vbv.visit_block_id = visit_blocks.id AND vbv.venue_id = :venue_id)
          SQL
          .order(:position, :id)
  end

  def active?
    status == ACTIVE
  end

  def text?
    kind == TEXT
  end

  def seating_policy?
    kind == SEATING_POLICY
  end

  def applies_to?(venue)
    venues.empty? || venues.include?(venue)
  end

  # Swap places with the block before this one at the location; false at the top.
  def move_up!
    move_by(-1)
  end

  # Swap places with the block after this one at the location; false at the bottom.
  def move_down!
    move_by(1)
  end

  def to_s
    title
  end

  private

  def place_last
    self.position = (VisitBlock.where(location_id: location_id).maximum(:position) || 0) + 1
  end

  # Swaps this block with its neighbour, then renumbers the location's blocks
  # 1..n so tied or gapped positions cannot turn a move into a no-op.
  def move_by(offset)
    moved = false
    transaction do
      ordered = VisitBlock.where(location_id: location_id).order(:position, :id).lock.to_a
      index = ordered.index { |block| block.id == id }
      target = index + offset
      if target.between?(0, ordered.size - 1)
        ordered[index], ordered[target] = ordered[target], ordered[index]
        renumber(ordered)
        moved = true
      end
    end
    moved
  end

  def renumber(ordered)
    ordered.each.with_index(1) do |block, number|
      block.update!(position: number) unless block.position == number
      self.position = number if block.id == id
    end
    clear_attribute_changes([:position])
  end

  def venues_at_location
    return if venues.all? { |venue| venue.location_id == location_id }

    errors.add(:venues, 'must all be at this location')
  end
end
