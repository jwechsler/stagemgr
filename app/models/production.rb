# A production is a show with one or more performances.  Items common to performances are grouped here.

class Production < ApplicationRecord
  include TextSanitizable

  attr_accessor :updated_by_user_id

  # :section: Production Constants
  #
  # These are common constants for production dataa

  PRODUCTION_STATUSES = (
  ACTIVE, PRIVATE, INACTIVE, PRESALE, SEASONSEATING =
    'Active', 'Private', 'Inactive', 'Presale', 'Season Seating')

  PRODUCTION_CLASSES = (
  PRIMETIME, SPECIAL_EVENT, PRIVATE_PARTY, CONFERENCE, OFF_TIME, CLASS, EXTERNAL =
    'Primetime', 'Special Event', 'Private Party', 'Conference', 'Off/Late night', 'Class', 'External'
)

  PROMO_SIZES = (
    LARGE, MEDIUM, THUMB =
      [550, 700], [275, 350], [125, 186]
  )

  # :section:

  validates :status, inclusion: { :in => PRODUCTION_STATUSES }
  validates :name, :season, :production_code, presence: true
  validates :production_code, uniqueness: { :message => "%{value} is already in use" }
  validates :production_code, length: { :in => 1..8 }
  validates :capacity, numericality: true
  validates :seat_map, inclusion: { in: lambda { |production|
    production.venue.seat_maps
  }, unless: proc { |production|
       production.seat_map.nil?
     } }
  validates_formatting_of :survey_link, :using => :url, :allow_blank => true
  validates_formatting_of :mailing_list_link, :using => :url, :allow_blank => true
  with_options if: :visible? do |visible_prod|
    visible_prod.validates_presence_of :opening_at
    visible_prod.validates_presence_of :closing_at
    visible_prod.validates_presence_of :press_opening_at
    visible_prod.validates_presence_of :first_preview_at
  end
  validate :correct_promo_mime_type
  include ProductionCapacityFloor

  # Prepended so it runs before the dependent destroys below. Performances are
  # declared (and so destroyed) before ticket classes: that removes their
  # allocations first, so no shift_to_code still points at a class by the time
  # TicketClass#check_for_shift_to_codes runs.
  before_destroy :ensure_no_ticket_orders, prepend: true
  belongs_to :venue, inverse_of: :productions
  belongs_to :theater, inverse_of: :productions
  belongs_to :seat_map, optional: true, inverse_of: :productions
  has_many :special_offers, inverse_of: :production
  has_many :performances, inverse_of: :production, dependent: :destroy
  has_many :ticket_classes, inverse_of: :production, dependent: :destroy
  has_many :ticket_orders, :source => :orders, :through => :performances
  before_validation :clean_values, :downcase_for_db
  before_validation :default_running_time, on: :create
  before_create :assign_default_ticket_classes
  after_create :assign_resourced_ticket_classes
  # removed until we fix/expose statistics
  # before_save :queue_statistics_recalc
  # Enqueued after commit: the job reads the production's status, so it must not
  # run against an uncommitted (or rolled back) change.
  after_commit :finalize_season_seating, :if => :saved_change_to_status?
  # Every performance's HouseCount caches this production's capacity in its
  # total_seats column, so a capacity edit -- or swapping the seat map that
  # supplies capacity for reserved seating -- invalidates all of them.
  after_commit :queue_house_count_refresh, on: :update, :if => :capacity_source_changed?
  before_save :update_performance_codes, :if => :production_code_changed?
  belongs_to :festival, optional: true, inverse_of: :productions
  has_and_belongs_to_many :addresses
  # Derived daily metrics; meaningless once the production is gone (and the
  # foreign key would otherwise refuse the delete).
  has_many :rate_of_sales, dependent: :delete_all

  # Productions whose order dates are real purchase dates (not keyed in later).
  scope :sales_recorded_in_house, -> { where(sales_recorded_externally: false) }

  # has_attached_file :promo, :path=>":rails_root/public/system/:attachment/:id/:style/:filename"
  has_one_attached :promo
  # , :styles => {:medium => "250x375>", :thumb => "125x186>"},
  #                  :path => ":rails_root/public/system/:attachment/:id/:style/:filename",
  #                  :url => "#{Rails.application.config.action_controller.relative_url_root}/system/:attachment/:id/:style/:filename"
  # validates_attachment_content_type :promo, :content_type => ["image/jpg", "image/jpeg", "image/png", "image/gif"]
  validates :promo, blob: { content_type: :image }

  def capacity
    seat_map&.capacity || read_attribute(:capacity)
  end

  def mark_allocation_sync_enqueued!
    Production.increment_counter(:allocation_sync_pending_count, id)
  end

  def mark_allocation_sync_completed!
    # Clamped at zero: a requeued job whose counter was already released on
    # failure would otherwise drive it negative and suppress future banners.
    Production.where(id: id)
              .where('allocation_sync_pending_count > 0')
              .update_all('allocation_sync_pending_count = allocation_sync_pending_count - 1')
  end

  def allocations_syncing?
    reload.allocation_sync_pending_count > 0
  end

  def to_s
    "#{name}, #{theater.name}"
  end

  def rest_path
    [theater, self]
  end

  def ensure_no_ticket_orders
    return unless ticket_orders.exists?

    errors.add(:base, 'Cannot delete a production with ticket orders')
    throw(:abort)
  end

  # Display label used by the production picker typeahead.
  def picker_label
    "#{season} - #{name} (#{theater.name})"
  end

  # :section: Production dates

  def running_dates
    first_performance_at.strftime('%B %d, %Y') + " through " + closing_at.strftime('%B %d, %Y')
  end

  def first_performance_at
    first_playing_date
  end

  def first_playing_date
    first_preview_at || press_opening_at || opening_at || Date.current + 10.years
  end

  def effective_closing_at
    closing_at || performances.where(status: Performance::ACTIVE).maximum(:performance_date)
  end

  # :section:

  # default sort for productions
  #
  # by status (positional by PRODUCTION_STATUSES, opening_at
  def <=>(other)
    [PRODUCTION_STATUSES.index(status) || 0, opening_at || Date.current, name || ''] <=>
      [PRODUCTION_STATUSES.index(other.status) || 0, other.opening_at || Date.current, other.name || '']
  end

  def now_playing?(through = nil)
    through ||= Date.current.end_of_week
    first_playing_date <= through && (closing_at.nil? || (closing_at >= Date.current))
  end

  def closed?
    closing_at.present? && closing_at < Date.current
  end

  # True while this show belongs inside its festival's grouped callout/block
  # rather than the regular listings: the festival must be active and still
  # have more than one upcoming show. A festival's lone remaining show rides
  # the normal listing flow again.
  def festival_grouped?
    return false unless festival&.active?

    festival.upcoming_productions.many?
  end

  def visible?
    Production.visible_statuses.include?(status)
  end

  def sellable_to_public?
    Production.on_sale_to_public_statues.include?(status)
  end

  # does this production have reserved seating?
  # true if a seatmap is defined

  def has_reserved_seating?
    !seat_map.nil?
  end

  def has_general_admission?
    seat_map.nil?
  end

  def inactive?
    status == Production::INACTIVE
  end

  def season_seating?
    status.eql?(Production::SEASONSEATING)
  end

  def use_ticket_email_templates?
    Production.performing_classes.include?(production_class)
  end

  # placeholder for email list management through plugin engine
  def attendees_on_email_list
    {}
  end

  def self.visible_statuses
    [ACTIVE, PRESALE]
  end

  def self.on_sale_statuses
    Production.on_sale_to_public_statuses + [SEASONSEATING]
  end

  def self.on_sale_to_public_statuses
    [ACTIVE, PRIVATE]
  end

  def self.performing_classes
    [PRIMETIME, SPECIAL_EVENT, OFF_TIME, EXTERNAL]
  end

  def self.sellable
    Production.where(status: Production.on_sale_statuses)
  end

  def self.sellable_to_public
    Production.where(status: Production.on_sale_to_public_statuses)
  end

  def self.visible
    Production.where(status: Production.visible_statuses)
  end

  def self.opening_after(after_date)
    Production.where('ifnull(productions.first_preview_at,productions.opening_at) > ?', after_date)
  end

  # LEGACY (pre-Festival): sole caller was order_mailer/_also_playing, which now
  # uses #additional_upcoming_entries so an active festival occupies a single
  # lottery slot instead of one slot per member show. Kept for compatibility.
  def self.additional_upcoming(order, location: upcoming_location_for(order))
    additional_upcoming_scope(order, location: location).limit(3)
  end

  # Same eligibility filters and rand-order as #additional_upcoming, but returns
  # every matching production (no LIMIT) so festival membership can be collapsed
  # in Ruby: the first member of an ACTIVE festival encountered becomes that
  # Festival (occupying a single lottery slot), later members of the same
  # festival are skipped, and members of an INACTIVE festival pass through as
  # plain productions. Returns a mixed [Production, Festival] list, capped at 3.
  # Pass +location+ when the caller has already resolved #upcoming_location_for.
  def self.additional_upcoming_entries(order, location: upcoming_location_for(order))
    entries = []
    seen_festival_ids = []
    additional_upcoming_scope(order, location: location).each do |production|
      festival = production.festival
      if festival&.active?
        next if seen_festival_ids.include?(festival.id)

        seen_festival_ids << festival.id
        entries << festival
      else
        entries << production
      end
      break if entries.size >= 3
    end
    entries.first(3)
  end

  # The location the "Also playing" sidebar is about: where the order's
  # performance is, or the home location when the order has no performance or
  # its production has no venue. Nil only when no home location is set up.
  def self.upcoming_location_for(order)
    VisitInformation.for(order).location || Location.home
  end

  # How far ahead a production may open and still be "upcoming" for the
  # "Also playing" sidebar.
  ADDITIONAL_UPCOMING_HORIZON = 3.months

  # Candidates form one pool in random order, drawn from three arms:
  # (a) every eligible production at the order's location, whichever theater
  #     presents it;
  # (b) every eligible production by a producing theater (Default or
  #     Co-production) or by the order's own theater, at any location;
  # (c) every eligible production, whichever theater presents it, at any
  #     location where a producing theater has a show in the window.
  # Eligible = in the show window and not already bought by the order's address.
  def self.additional_upcoming_scope(order, location: upcoming_location_for(order))
    reach = additional_upcoming_reach(location, upcoming_theater_ids_for(order))
    scope = Production.left_joins(:venue)
                      .where(additional_upcoming_window)
                      .where(additional_upcoming_not_bought(order))
                      .preload(:theater, venue: :location)
    scope = scope.where(reach) if reach
    scope.order(Rails.configuration.x.rand_clause)
  end
  private_class_method :additional_upcoming_scope

  # The show-window part of eligibility: visible, a primetime production,
  # running past this week and opening within the horizon.
  def self.additional_upcoming_window
    [<<~SQL.squish,
      productions.closing_at > :after_date and productions.opening_at < :future_date
      and productions.status in (:visible) and productions.production_class in (:visible_classes)
    SQL
     { :visible => Production.visible_statuses,
       :visible_classes => [Production::PRIMETIME],
       :after_date => Time.current.end_of_week,
       :future_date => ADDITIONAL_UPCOMING_HORIZON.from_now }]
  end
  private_class_method :additional_upcoming_window

  # Excludes productions the order's address already holds an order for.
  def self.additional_upcoming_not_bought(order)
    [<<~SQL.squish, { :order_address => order.address.id }]
      not exists (select * from performances where performances.status != 'Inactive'
        and performances.production_id = productions.id
        and performances.id in (select performance_id from orders where address_id = :order_address))
    SQL
  end
  private_class_method :additional_upcoming_not_bought

  # Subquery of the location ids (buildings, not rooms) where a producing
  # theater (Default or Co-production) has a production in the show window.
  # Deliberately no "already bought" exclusion: a location still counts when
  # the buyer has a ticket to the producing theater's show there. Kept as a
  # subquery so the candidates stay a single SQL query.
  def self.producing_location_ids
    Production.joins(:venue, :theater)
              .where(theaters: { theater_class: Theater::PRODUCING_CLASSES })
              .where(additional_upcoming_window)
              .where.not(venues: { location_id: nil })
              .select('venues.location_id')
  end
  private_class_method :producing_location_ids

  # Every producing theater (Default and Co-production), plus the order's own
  # theater when it has one.
  def self.upcoming_theater_ids_for(order)
    producing_ids = Theater.where(theater_class: [Theater::DEFAULT, Theater::COPRO]).pluck(:id)
    (producing_ids + [order.theater_id]).compact.uniq
  end
  private_class_method :upcoming_theater_ids_for

  # Arel condition: at a venue of +location+ OR by one of +theater_ids+ OR at
  # a location where a producing theater has a show (#producing_location_ids).
  # Nil (no restriction) when neither location nor theaters is known; the
  # third arm is empty then anyway, as there is no producing theater.
  def self.additional_upcoming_reach(location, theater_ids)
    conditions = []
    conditions << Venue.arel_table[:location_id].eq(location.id) if location
    conditions << arel_table[:theater_id].in(theater_ids) if theater_ids.any?
    return if conditions.empty?

    conditions << Venue.arel_table[:location_id].in(producing_location_ids.arel)
    conditions.reduce { |reach, condition| reach.or(condition) }
  end
  private_class_method :additional_upcoming_reach

  def self.running_week_of(check_date)
    start_of_week = check_date.beginning_of_week
    end_of_week = check_date.end_of_week
    Production.where(
      'ifnull(productions.first_preview_at,productions.opening_at) <= ? and productions.closing_at >= ?',
      end_of_week,
      start_of_week
    )
  end

  #
  # Flush out old unused productions from status
  #
  def self.inactivate_unused
    productions = Production.where("status = :active_status and closing_at < :closing_date and updated_at <= :last_mod_check",
                                   { closing_date: Date.current - 3.years, active_status: Production::ACTIVE,
                                     last_mod_check: Time.now - 14.days })
    productions.each do |prod|
      prod.status = INACTIVE
      prod.save
    end
  end

  def price_range
    min_price = nil
    max_price = TicketClass.maximum(:ticket_price,
                                    :conditions => [
                                      'web_visible = ? and production_id = ? and show_in_pricing_range = ?', true, id, true
                                    ])
    performances.each do |perf|
      next unless perf.performance_date >= Date.current && perf.visible?
      visible = perf.ticket_class_allocations.select do |tca|
        tca.available? && tca.ticket_class.web_visible?
      end
      visible.each do |tca|
        min_price = min_price.nil? ? tca.ticket_class.ticket_price : [tca.ticket_class.ticket_price, min_price].min
      end
    end
    [min_price, max_price]
  end

  def service_item_templates_new
    if override_service_items.blank?
      theater.service_item_templates_new
    else
      ServiceItemTemplate.where(name: service_item_template_list(override_service_items))
    end
  end

  def service_item_templates_first_exchange
    if override_service_items.blank?
      theater.service_item_templates_first_exchange
    else
      ServiceItemTemplate.where(name: service_item_template_list(override_first_exchange_items))
    end
  end

  def service_item_templates_addl_exchange
    if override_first_exchange_items.blank?
      theater.service_item_templates_addl_exchange
    else
      ServiceItemTemplate.where(name: service_item_template_list(override_addl_exchange_items))
    end
  end

  def service_item_template_list(service_item_list)
    itm = service_item_list.nil? ? '' : service_item_list
    itm.split(',').map { |a| a.strip }
  end

  # @todo the below are hooks for markdown feature as planned

  private

  # When a production code is changed, performance codes are made to match
  def update_performance_codes
    performances.select { |perf| perf.performance_code.starts_with?(production_code_was) }.each do |perf|
      perf.performance_code = perf.performance_code.sub(production_code_was, production_code)
      perf.save!
    end
  end

  def clean_values
    production_code.upcase! unless production_code.nil?
    scrub_string_attributes
  end

  def assign_default_ticket_classes
    defaults = DefaultTicketClass.all
    defaults.each do |tcd|
      tc = TicketClass.new
      tc.attributes = tcd.to_hash
      ticket_classes << tc
    end
    self
  end

  # Materialize the shadow rows for every ResourcedTicketClass covering this
  # production's venue, so a brand-new production offers the shared equipment
  # immediately instead of waiting for the next resource save.
  #
  # Deliberately NOT folded into assign_default_ticket_classes: resources are
  # persistent global objects, not templates, and that method's blind
  # `attributes = to_hash` copy must never see the pool attributes or the
  # back-reference.
  def assign_resourced_ticket_classes
    ResourcedTicketClass.joins(:venues).where(venues: { id: venue_id }).find_each do |resource|
      tc = TicketClass.new(production: self, resourced_ticket_class: resource)
      tc.synced_from_resource = true
      tc.attributes = resource.shadow_attributes
      tc.save!
    rescue ActiveRecord::RecordInvalid => e
      # Usually a class_code collision with a default ticket class of the same
      # code. Never adopt the existing row; log and carry on so the production
      # itself still saves.
      Rails.logger.warn(
        "Production#assign_resourced_ticket_classes: could not add '#{resource.class_code}' " \
        "to #{production_code} (#{id}) - #{e.message}"
      )
    end
    self
  end

  # Running time drives the equipment occupancy window used by
  # ResourcedTicketClass, so a blank value would silently fall back to the
  # server.yml assumption on every calculation. Pre-fill it from that same key
  # at creation time and let staff correct it.
  def default_running_time
    return if running_time.present?

    configured = Rails.configuration.x.server_config['resourced_default_runtime_minutes']
    self.running_time = configured.to_i if configured.present?
  end

  def manage_after_save_active
    return unless status == ACTIVE && saved_change_to_status?
      run_callbacks :save_active
    
  end

  def manage_after_save_private
    return unless status == PRIVATE && saved_change_to_status?
      run_callbacks :save_private
    
  end

  def production_code_autocomplete_display
    prod = Production.find(id)
    "#{production_code} [#{prod.name}, #{prod.theater.name}]"
  end

  def downcase_for_db
    custom_label.downcase! unless custom_label.nil?
  end

  # when status changes from SEASON SEATING
  def finalize_season_seating
    return unless status_previously_was.eql?(SEASONSEATING)

    Resque.enqueue(FinalizeSeasonSeating, id, updated_by_user_id)
  end

  # True when this save moved either input to #capacity: the manual count used
  # by general admission, or the seat map whose seat count overrides it.
  def capacity_source_changed?
    saved_change_to_capacity? || saved_change_to_seat_map_id?
  end

  def queue_house_count_refresh
    Resque.enqueue(RefreshProductionHouseCountsJob, id)
  end
end

# Non-engine code
class Production
  def use_myemma_attendee_group
    if myemma_attendee_group.blank?
theater.nil? ? nil : theater.myemma_attendee_group
else
myemma_attendee_group
end
  end

  def my_emma_disabled?
    MyEmma.disabled?
  end

  def my_emma_group_name
    "#{season} #{name} Attendee"
  end

  def sync_attendees_on_email_list
    email_members = attendees_on_email_list
    email_members.each do |email, member|
      puts "Syncing #{email}"
      next unless member.remoteid.blank?
      a = Address.find_by(email: email)
      unless a.nil?
        member.remoteid = a.id.to_s
        member.save
      end
    end
    email_members
  end

  def attendees_on_email_list
    members_by_email = {}
    unless MyEmma.disabled? || use_myemma_attendee_group.nil?
      grp = MyEmma::Group.find(use_myemma_attendee_group)
      if grp.group_name.present?
        members = grp.members

        members.each do |m|
          members_by_email[m.email.downcase] = m unless m.email.nil?
        end
      end
    end
    members_by_email
  end

  def copy_myemma_attendees_to_theater
    result = false
    unless myemma_attendee_group.nil? || theater.myemma_attendee_group.nil?
      grp = MyEmma::Group.find(myemma_attendee_group)
      if grp.nil?
        throw "Group #{myemma_attendee_group} not found.  Skipping migration"
      else
        result = grp.copy_members_to_group(theater.myemma_attendee_group)
        if result then
          self.myemma_attendee_group = nil
          result = save
        end
      end
    end
    result
  end

  # utility to add a set of holds to every performance
  #
  # <b>DEPRECATED:</b> Use bulk order import function instead

  def add_hold_to_every_performance(address, number_of_tickets, ticket_class_code)
    ticket_class = ticket_classes.select { |tc| tc.class_code == ticket_class_code }.first
    performances.each do |p|
      o = TicketOrder.create(:status => Order::HOLD, :address => address, :performance => p,
                             :payment_type => CashPaymentType.first)
      o.ticket_line_items.build(:ticket_class => ticket_class, :ticket_count => number_of_tickets)
      unless o.save
        o.destroy
        puts "Couldn't create hold for #{p.performance_code}"
      end
    end
    nil
  end

  private def correct_promo_mime_type
    return unless promo.attached? && !promo.content_type.in?(%w(image/jpeg image/png))
      errors.add(:promo, 'must be a JPEG or PNG')
    
  end
end

# @todo exaact to MyEmma engine
