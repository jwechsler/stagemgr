# The fixed cast of theaters, shows, orders, patrons and users that the
# authorization matrix specs are written against.
#
# Theaters carry explicit classes and unique names: the :theater factory
# defaults to the Default class and finds an existing row by name.
#
#   default_theater  Default class (the house)
#   theater_a/b/c    Visiting
#   resident_theater Resident
#   copro_theater    Co-production
#
# Every theater has a production. Theaters A, B and the default theater also
# have a performance, a ticket order and a donation order credited to them.
# producer_own and box_office each have a stored file (a finished report).
module AuthorizationMatrix
  class World
    THEATERS = {
      default_theater: ['Matrix House', Theater::DEFAULT],
      theater_a: ['Matrix Company A', Theater::VISITING],
      theater_b: ['Matrix Company B', Theater::VISITING],
      theater_c: ['Matrix Company C', Theater::VISITING],
      resident_theater: ['Matrix Resident Company', Theater::RESIDENT],
      copro_theater: ['Matrix Co-producer', Theater::COPRO]
    }.freeze

    # Which theaters each Producer persona belongs to.
    PRODUCER_THEATERS = {
      producer_own: %i[theater_a],
      producer_other: %i[theater_b],
      producer_default: %i[default_theater],
      producer_resident_own: %i[theater_a resident_theater],
      producer_multi: %i[theater_a theater_c],
      producer_copro: %i[copro_theater]
    }.freeze

    SUFFIXES = { default_theater: :default, theater_a: :a, theater_b: :b, theater_c: :c,
                 resident_theater: :resident, copro_theater: :copro }.freeze
    WITH_ORDERS = %i[default_theater theater_a theater_b].freeze

    # default_first: false creates the default theater after the others, so it
    # does not hold the lowest theater id.
    def self.build(default_first: true)
      new.tap { |world| world.send(:build, default_first) }
    end

    def initialize
      @records = {}
    end

    def [](key)
      @records.fetch(key)
    end

    delegate :key?, to: :@records

    def respond_to_missing?(name, include_private = false)
      @records.key?(name) || super
    end

    def method_missing(name, *args)
      return super unless @records.key?(name) && args.empty?

      @records[name]
    end

    # The persona's user record, nil for :anonymous.
    def user(persona)
      persona == :anonymous ? nil : self[persona]
    end

    def ability(persona)
      Ability.new(user(persona))
    end

    def ids(keys)
      Array(keys).map { |key| self[key].id }
    end

    private

    def build(default_first)
      build_theaters(default_first)
      THEATERS.each_key { |key| build_show(key) }
      WITH_ORDERS.each { |key| build_orders(key) }
      build_offers
      build_patrons
      build_users
      build_stored_files
    end

    def build_theaters(default_first)
      keys = THEATERS.keys
      keys = keys.rotate(1) unless default_first
      keys.each do |key|
        name, theater_class = THEATERS.fetch(key)
        @records[key] = FactoryBot.create(:theater, name: name, theater_class: theater_class, accepts_donations: true)
      end
    end

    def build_show(theater_key)
      suffix = SUFFIXES.fetch(theater_key)
      @records[:"production_#{suffix}"] =
        FactoryBot.create(:production, theater: self[theater_key], name: "Matrix Show #{suffix}",
                                       production_code: "MX#{suffix.to_s.upcase[0, 4]}")
    end

    def build_orders(theater_key)
      suffix = SUFFIXES.fetch(theater_key)
      production = self[:"production_#{suffix}"]
      performance = FactoryBot.create(:performance, production: production, performance_date: Date.current + 3.days)
      @records[:"performance_#{suffix}"] = performance
      @records[:"ticket_class_#{suffix}"] = production.reload.ticket_classes.first
      @records[:"patron_order_#{suffix}"] = patron("Ticket#{suffix}")
      @records[:"ticket_order_#{suffix}"] =
        FactoryBot.create(:ticket_order, :for_a_single_ticket, :paid_with_cash,
                          performance: performance, address: self[:"patron_order_#{suffix}"])
      @records[:"patron_donor_#{suffix}"] = patron("Donor#{suffix}")
      @records[:"donation_order_#{suffix}"] =
        FactoryBot.create(:donation_order, theater: self[theater_key], status: Order::PROCESSED,
                                           address: self[:"patron_donor_#{suffix}"])
    end

    # A flex pass offer's theater is a redemption restriction: only that
    # theater, or (exclude_theater) every theater but that one.
    def build_offers
      @records[:offer_only_a] = offer('Matrix Pass Only A', theater: theater_a)
      @records[:offer_only_b] = offer('Matrix Pass Only B', theater: theater_b)
      @records[:offer_house] = offer('Matrix Pass House')
      @records[:offer_all_but_a] = offer('Matrix Pass All But A', theater: theater_a, exclude_theater: true)
      @records[:offer_not_public] = offer('Matrix Pass Staff Sold', on_sale_to_public: false)
      @records[:patron_pass_holder] = patron('Passholder')
      @records[:flex_pass_order] =
        FactoryBot.create(:flex_pass_order, flex_pass_offer: offer_house, address: patron_pass_holder)
      build_pass_order_with_theater
    end

    # A pass order that carries theater A's id, as some older pass orders do.
    # Buying a pass does not make its buyer a patron of that theater.
    def build_pass_order_with_theater
      @records[:patron_pass_order_a] = patron('PassAtA')
      @records[:flex_pass_order_a] =
        FactoryBot.create(:flex_pass_order, flex_pass_offer: offer_only_a, address: patron_pass_order_a)
      flex_pass_order_a.update_column(:theater_id, theater_a.id)
    end

    def build_patrons
      @records[:patron_tag_a] = patron('Tagged')
      AddressTag.create!(address: patron_tag_a, theater: theater_a, tag_label: 'Matrix List', tag_value: 'yes')
      @records[:patron_lgl] = patron('Linked')
      patron_lgl.set_lgl_id!('990001')
      @records[:patron_unrelated] = patron('Unrelated')
    end

    def build_users
      PRODUCER_THEATERS.each do |persona, theater_keys|
        @records[persona] = FactoryBot.create(:user, :producer, theaters: theater_keys.map { |key| self[key] })
      end
      @records[:box_office] = FactoryBot.create(:user, :box_office)
      @records[:administrator] = FactoryBot.create(:admin_user)
    end

    def build_stored_files
      %i[producer_own box_office].each do |persona|
        file = FileStore.create!(user: self[persona], worker: FileStore::REPORT, notes: 'Matrix report')
        file.datafile.attach(io: StringIO.new("name\nMatrix\n"), filename: "matrix-#{persona}.csv",
                             content_type: 'text/csv')
        @records[:"stored_file_#{persona}"] = file
      end
    end

    def offer(name, **attributes)
      FactoryBot.create(:flex_pass_offer, name: name, **attributes)
    end

    def patron(last_name)
      FactoryBot.create(:address, first_name: 'Matrix', last_name: last_name, full_name: "Matrix #{last_name}")
    end
  end
end
