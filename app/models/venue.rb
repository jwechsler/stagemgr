class Venue < ApplicationRecord
  validates :name, :ordinal_sort, presence: true
  has_many :productions, inverse_of: :venue
  has_many :seat_maps, inverse_of: :venue
  # A device left pointing at a deleted venue would refuse every ticket.
  has_many :scanner_devices, dependent: :nullify
  belongs_to :location
  has_and_belongs_to_many :visit_blocks, join_table: 'visit_blocks_venues' # rubocop:disable Rails/HasAndBelongsToMany

  before_validation :normalize_ticket_printer

  # A visit block limited to this venue would otherwise be left invalid or,
  # with its last venue gone, silently widened to every venue at the location.
  before_destroy :keep_while_named_by_visit_blocks
  validate :location_kept_while_named_by_visit_blocks, on: :update

  # SQL mirror of Production#first_playing_date before its 10-years-out default.
  FIRST_PLAYING_SQL = 'COALESCE(productions.first_preview_at, productions.press_opening_at, productions.opening_at)'.freeze
  # How far ahead a venue away from the home location looks for an opening.
  AWAY_LOOKAHEAD = 2.weeks

  # The SQL narrows the rows loaded (a venue holds hundreds of past
  # productions); the Ruby predicates still decide, so behaviour is exactly
  # that of filtering every production.
  def now_playing(production_class, through = nil)
    playing(current_candidates(production_class), production_class, through)
  end

  # What a venue away from the home location lists: only productions by a
  # producing theater (Default or Co-production), playing now or opening
  # within AWAY_LOOKAHEAD.
  def producing_now_playing(production_class)
    candidates = current_candidates(production_class)
                 .joins(:theater)
                 .where(theaters: { theater_class: [Theater::DEFAULT, Theater::COPRO] })
    playing(candidates, production_class, Date.current + AWAY_LOOKAHEAD)
  end

  def now_playing_or_next_up(production_class, through = nil)
    prods = now_playing(production_class, through)
    if prods.empty?
      future_prods = future_candidates(production_class).select do |p|
        p.first_playing_date > Date.current && p.visible? && p.production_class == production_class
      end.sort { |p1, p2| p1.first_preview_at <=> p2.first_preview_at }
      prods = [future_prods.first] unless future_prods.empty?
    end
    prods
  end

  # Derived from the location's visit blocks rather than stored on the venue,
  # so the capability and the wording patrons receive cannot disagree.
  def offers_digital_tickets?
    VisitBlock.digital_ticket_for(self).present?
  end

  # A venue away from the house's own building.
  def external?
    !location.home?
  end

  def <=>(other)
    ordinal_sort <=> other.ordinal_sort
  end

  private

  # A blank handle means the default printer, stored as nil. Any other handle
  # is kept as given, even one this environment's config/ticket_print.yml does
  # not define: a production data pull must stay saveable here.
  def normalize_ticket_printer
    self.ticket_printer = ticket_printer.to_s.strip.presence
  end

  def keep_while_named_by_visit_blocks
    return unless visit_blocks.exists?

    errors.add(:base, "Venue is named by visit blocks (#{visit_block_titles}). Edit those blocks first.")
    throw :abort
  end

  def location_kept_while_named_by_visit_blocks
    return unless location_id_changed? && visit_blocks.exists?

    errors.add(:location, "can't change: the venue is named by visit blocks (#{visit_block_titles}). " \
                          'Edit those blocks first.')
  end

  def visit_block_titles
    visit_blocks.order(:position, :id).map(&:title).join(', ')
  end

  def playing(candidates, production_class, through)
    candidates.select do |p|
      p.now_playing?(through) && p.visible? && p.production_class == production_class
    end
  end

  def visible_productions(production_class)
    productions.where(status: Production.visible_statuses, production_class: production_class)
  end

  # Not yet closed; Production#now_playing? decides the rest.
  def current_candidates(production_class)
    visible_productions(production_class).where('productions.closing_at IS NULL OR productions.closing_at >= ?',
                                                Date.current)
  end

  # First playing date in the future, or no dates at all (first_playing_date
  # then falls back to ten years out, which is always in the future).
  def future_candidates(production_class)
    visible_productions(production_class).where("#{FIRST_PLAYING_SQL} > ? OR #{FIRST_PLAYING_SQL} IS NULL",
                                                Date.current)
  end
end
