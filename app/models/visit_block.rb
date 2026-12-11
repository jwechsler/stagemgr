# One block of visit information a location sends patrons: a titled markdown
# text, the built-in seating policy, or the wording that goes with a digital
# ticket's QR code. A block with no venues applies to every venue at its
# location; selecting venues limits it to those.
class VisitBlock < ApplicationRecord
  include TextSanitizable

  VISIT_BLOCK_KINDS = (
    TEXT, SEATING_POLICY, DIGITAL_TICKET = 'text', 'seating_policy', 'digital_ticket'
  )

  # The form's "Applies to" choice: every venue at the location, or only the
  # venues checked.
  VENUE_SCOPES = (
    ALL_VENUES, SOME_VENUES = 'all', 'some'
  )

  attr_writer :venue_scope

  before_validation :scrub_string_attributes
  before_validation :apply_venue_scope
  before_create :place_last

  belongs_to :location, inverse_of: :visit_blocks
  # A plain join with no attributes of its own, like the app's other venue
  # joins. Named explicitly: Rails would otherwise expect venues_visit_blocks.
  has_and_belongs_to_many :venues, join_table: 'visit_blocks_venues' # rubocop:disable Rails/HasAndBelongsToMany

  validates :kind, inclusion: { in: VISIT_BLOCK_KINDS }
  validates :title, presence: true
  validates :body, presence: true, if: -> { text? || digital_ticket? }
  validate :venues_at_location
  validate :venues_chosen_when_limited
  validate :one_seating_policy_per_location, if: :seating_policy?
  validate :one_digital_ticket_block_per_venue, if: :digital_ticket?

  # The blocks a patron of +venue+ receives, in order: those of the venue's
  # location with no venues selected, or with +venue+ among them. One query,
  # however many blocks the location has.
  def self.for_venue(venue)
    where(location_id: venue.location_id)
      .where(<<~SQL.squish, venue_id: venue.id)
        NOT EXISTS (SELECT 1 FROM visit_blocks_venues vbv WHERE vbv.visit_block_id = visit_blocks.id)
        OR EXISTS (SELECT 1 FROM visit_blocks_venues vbv
                   WHERE vbv.visit_block_id = visit_blocks.id AND vbv.venue_id = :venue_id)
      SQL
      .order(:position, :id)
  end

  # The digital ticket block that applies to +venue+, or nil. The overlap
  # validation keeps it to at most one.
  def self.digital_ticket_for(venue)
    for_venue(venue).find_by(kind: DIGITAL_TICKET)
  end

  def text?
    kind == TEXT
  end

  def seating_policy?
    kind == SEATING_POLICY
  end

  def digital_ticket?
    kind == DIGITAL_TICKET
  end

  # The scope the form last submitted, else the one the saved venues imply.
  def venue_scope
    @venue_scope.presence || (venues.empty? ? ALL_VENUES : SOME_VENUES)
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
  # 1..n so tied or gapped positions cannot turn a move into a no-op. Digital
  # ticket blocks are left out: their position has no effect on mail, so
  # swapping with one would look like a move that did nothing.
  def move_by(offset)
    moved = false
    transaction do
      ordered = VisitBlock.where(location_id: location_id).where.not(kind: DIGITAL_TICKET)
                          .order(:position, :id).lock.to_a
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
      # Skips validations: a reorder must not depend on other blocks being valid.
      block.update_columns(position: number, updated_at: Time.current) unless block.position == number
      self.position = number if block.id == id
    end
    clear_attribute_changes([:position])
  end

  # Resolved here rather than in the writer so that venue_scope and
  # venue_ids may be assigned in either order.
  def apply_venue_scope
    self.venues = [] if @venue_scope == ALL_VENUES
  end

  def venues_chosen_when_limited
    return unless @venue_scope == SOME_VENUES && venues.empty?

    errors.add(:venues, 'choose at least one venue, or apply the block to all venues')
  end

  def one_seating_policy_per_location
    others = VisitBlock.where(location_id: location_id, kind: SEATING_POLICY)
    others = others.where.not(id: id) if persisted? # NOT id = NULL would match nothing
    return unless others.exists?

    errors.add(:kind, 'this location already has a seating and admission block')
  end

  # A venue may have only one digital ticket block: a block for all venues
  # conflicts with any other, and two limited blocks conflict on a shared venue.
  def one_digital_ticket_block_per_venue
    others = VisitBlock.where(location_id: location_id, kind: DIGITAL_TICKET).includes(:venues)
    others = others.where.not(id: id) if persisted? # NOT id = NULL would match nothing
    return unless others.any? { |other| digital_overlap?(other) }

    errors.add(:venues, 'overlap another digital ticket block; a venue can have only one')
  end

  def digital_overlap?(other)
    venues.empty? || other.venues.empty? || venues.to_a.intersect?(other.venues.to_a)
  end

  def venues_at_location
    return if venues.all? { |venue| venue.location_id == location_id }

    errors.add(:venues, 'must all be at this location')
  end
end
