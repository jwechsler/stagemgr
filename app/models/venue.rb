class Venue < ApplicationRecord
  validates :name, :ordinal_sort, presence: true
  has_many :productions, inverse_of: :venue
  has_many :seat_maps, inverse_of: :venue
  belongs_to :location
  has_and_belongs_to_many :visit_blocks, join_table: 'visit_blocks_venues' # rubocop:disable Rails/HasAndBelongsToMany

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

  # A venue away from the house's own building.
  def external?
    !location.home?
  end

  def <=>(other)
    ordinal_sort <=> other.ordinal_sort
  end

  private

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
