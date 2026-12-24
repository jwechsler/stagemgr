# Who the authorization matrix asks about. Producer personas are named for
# their theaters in AuthorizationMatrix::World::PRODUCER_THEATERS.
module AuthorizationMatrix
  STAFF = %i[box_office administrator].freeze
  PRODUCERS = %i[producer_own producer_other producer_default producer_resident_own producer_multi
                 producer_copro].freeze

  # Personas of the Ability-layer matrix (spec/models/ability_matrix_spec.rb).
  ABILITY_PERSONAS = [:anonymous, *PRODUCERS, *STAFF].freeze

  # Personas of the request matrix. The other Producers appear in targeted
  # request specs only.
  REQUEST_PRODUCERS = %i[producer_own producer_other].freeze
  REQUEST_PERSONAS = [:anonymous, *REQUEST_PRODUCERS, *STAFF].freeze

  # An id no record has.
  MISSING_ID = 999_999

  # Expands the group keys :producers, :staff and :everyone in a cells hash
  # into one entry per persona. A persona named on its own wins over a group.
  def self.expand_cells(cells, personas)
    groups = { everyone: personas, producers: personas & PRODUCERS, staff: personas & STAFF }
    grouped, single = cells.partition { |key, _| groups.key?(key) }
    expanded = grouped.flat_map { |key, value| groups[key].map { |persona| [persona, value] } }.to_h
    expanded.merge!(single.to_h)
    unknown = expanded.keys - personas
    raise ArgumentError, "unknown persona #{unknown.inspect}" if unknown.any?

    expanded
  end
end
