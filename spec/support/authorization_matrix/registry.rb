# Holds the rows of both authorization matrices and the small DSLs the row
# files are written in.
#
# Rows live in spec/support/authorization_matrix/ability_rows/*.rb and
# rows/*.rb. Rows can also be loaded from a second directory, for trying rows
# out before they are added here: point AUTHZ_PRIVATE_ROWS at a directory
# holding ability/*.rb and requests/*.rb in the same format. Cells given for
# the same row in different files are merged, and two files may not disagree
# on a cell.
module AuthorizationMatrix
  ROOT = File.expand_path(__dir__)

  AbilityRow = Struct.new(:section, :action, :subject, :cells) do
    def label
      "#{action.inspect} on #{subject.is_a?(Class) ? subject.name : subject}"
    end
  end

  ReachRow = Struct.new(:model, :cells)

  RequestRow = Struct.new(:key, :variant, :verb, :path, :options, :cells, :missing) do
    def label
      [key, variant].compact.join(' / ')
    end
  end

  class Conflict < StandardError; end

  class << self
    def ability_rows
      @ability_rows ||= {}
    end

    def reach_rows
      @reach_rows ||= {}
    end

    def request_rows
      @request_rows ||= {}
    end

    # Cells deliberately left without an expectation, as
    # { [key, variant] => personas }.
    def unasserted_cells
      @unasserted_cells ||= {}
    end

    def extra_dir
      ENV['AUTHZ_PRIVATE_ROWS'].presence
    end

    def extra_rows?
      extra_dir.present?
    end

    def load_ability_rows
      @ability_rows = {}
      @reach_rows = {}
      load_dir(File.join(ROOT, 'ability_rows'))
      load_dir(File.join(extra_dir, 'ability')) if extra_rows?
      self
    end

    def load_request_rows
      @request_rows = {}
      @unasserted_cells = {}
      load_dir(File.join(ROOT, 'rows'))
      load_dir(File.join(extra_dir, 'requests')) if extra_rows?
      self
    end

    def ability(section, &)
      AbilityDsl.new(section).instance_eval(&)
    end

    def requests(controller, &)
      RequestDsl.new(controller).instance_eval(&)
    end

    def merge_cells(existing, added, label)
      added.each do |persona, value|
        if existing.key?(persona) && existing[persona] != value
          raise Conflict, "#{label}: #{persona} is both #{existing[persona].inspect} and #{value.inspect}"
        end

        existing[persona] = value
      end
    end

    private

    # Dir[] returns the files sorted, so the load order is stable.
    def load_dir(dir)
      Dir[File.join(dir, '*.rb')].each { |file| load file }
    end
  end

  class AbilityDsl
    def initialize(section)
      @section = section
    end

    # May each persona do `action` to `subject`? The subject is a World key
    # (a record), a class, or a bare symbol subject such as :import_operations.
    def check(action, subject, allow: [], deny: [])
      cells = AuthorizationMatrix.expand_cells(Array(deny).index_with(false), ABILITY_PERSONAS)
      cells.merge!(AuthorizationMatrix.expand_cells(Array(allow).index_with(true), ABILITY_PERSONAS))
      row = AuthorizationMatrix.ability_rows[[action, subject]] ||= AbilityRow.new(@section, action, subject, {})
      AuthorizationMatrix.merge_cells(row.cells, cells, row.label)
    end

    # Which records of `model` accessible_by returns for each persona: :all,
    # :none or a list of World keys.
    def reach(model, **cells)
      row = AuthorizationMatrix.reach_rows[model] ||= ReachRow.new(model, {})
      expanded = AuthorizationMatrix.expand_cells(cells, ABILITY_PERSONAS)
      AuthorizationMatrix.merge_cells(row.cells, expanded, "#{model} reach")
    end
  end

  class RequestDsl
    OUTCOMES = %i[ok login denied not_found no_action].freeze
    OPTIONS = %i[params xhr as headers unchanged].freeze

    def initialize(controller)
      @controller = controller
    end

    # One request and what each persona gets back.
    #
    #   row :show, :get, ->(w) { "/admin/theaters/#{w.theater_a.id}" },
    #       variant: 'theater A', anonymous: :login, producer_own: :ok
    #
    # path and params: are a value or a lambda taking the World. unchanged: is
    # a lambda whose value must be the same after a request that is refused.
    def row(action, verb, path, variant: nil, **rest)
      options = rest.slice(*OPTIONS)
      key = "#{@controller}##{action}"
      rows = AuthorizationMatrix.request_rows
      raise Conflict, "#{key} / #{variant.inspect} is defined twice" if rows.key?([key, variant])

      rows[[key, variant]] = RequestRow.new(key, variant, verb, path, options, {}, nil)
      cells(action, variant: variant, **rest.except(*OPTIONS))
    end

    # Adds cells to a row defined elsewhere.
    def cells(action, variant: nil, **cells)
      row = fetch(action, variant)
      expanded = AuthorizationMatrix.expand_cells(cells, REQUEST_PERSONAS)
      bad = expanded.values.uniq - OUTCOMES
      raise ArgumentError, "#{row.label}: unknown outcome #{bad.inspect}" if bad.any?

      AuthorizationMatrix.merge_cells(row.cells, expanded, row.label)
    end

    # The same request for an id no record has must get these personas the
    # same response as the row itself.
    def missing_id(action, path, variant: nil, personas: REQUEST_PRODUCERS)
      row = fetch(action, variant)
      row.missing = { path: path, personas: ((row.missing || {})[:personas] || []) | Array(personas) }
    end

    # The seven standard rows of a resource: index, new, create, show, edit,
    # update and destroy. record: is a lambda taking the World and returning
    # the record the member rows act on; attributes: is posted under key:.
    # cells: applies to every row and overrides: replaces it for the named
    # actions. only: and except: choose among the seven; unchanged: applies
    # to create, update and destroy.
    # rubocop:disable Metrics/ParameterLists -- one call describes seven rows
    def resource_rows(base, record:, key:, cells:, attributes: {}, overrides: {}, only: nil, except: [],
                      unchanged: nil)
      # rubocop:enable Metrics/ParameterLists
      member = ->(suffix) { ->(w) { "#{resolve(base, w)}/#{record.call(w).id}#{suffix}" } }
      body = ->(w) { { key => resolve(attributes, w) } }
      standard = {
        index: [:get, base, {}], new: [:get, ->(w) { "#{resolve(base, w)}/new" }, {}],
        create: [:post, base, { params: body }], show: [:get, member.call(''), {}],
        edit: [:get, member.call('/edit'), {}], update: [:patch, member.call(''), { params: body }],
        destroy: [:delete, member.call(''), {}]
      }
      standard.slice(*(only || standard.keys)).except(*except).each do |action, (verb, path, options)|
        options = options.merge(unchanged: unchanged) if unchanged && %i[create update destroy].include?(action)
        row(action, verb, path, **options, **overrides.fetch(action, cells))
      end
    end

    # Names cells that have no expectation yet, so the completeness guard
    # does not count them as forgotten: the row's parameters are too few for
    # the action to complete for these personas.
    def unasserted(action, *personas, variant: nil)
      row = fetch(action, variant)
      list = AuthorizationMatrix.unasserted_cells[[row.key, row.variant]] ||= []
      list.concat(AuthorizationMatrix.expand_cells(personas.flatten.index_with(true), REQUEST_PERSONAS).keys)
    end

    # Cells for a controller only box office and administrators use.
    def staff_only
      { anonymous: :login, producers: :denied, staff: :ok }
    end

    def admin_only
      { anonymous: :login, producers: :denied, box_office: :denied, administrator: :ok }
    end

    def missing
      MISSING_ID
    end

    private

    def resolve(value, world)
      value.respond_to?(:call) ? value.call(world) : value
    end

    def fetch(action, variant)
      AuthorizationMatrix.request_rows.fetch(["#{@controller}##{action}", variant]) do
        raise KeyError, "no row #{@controller}##{action} / #{variant.inspect}; define it with row first"
      end
    end
  end
end
