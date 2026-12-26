require 'street_address'
require 'csv'

class Address < ApplicationRecord
  include LglLinkable

  # audited only:[:first_name, :last_name, :line1, :line2, :email, :city, :state, :zipcode, :phone], max_audits: 30

  validates :full_name, presence: true
  validates :email, :email => true, :allow_blank => true
  before_validation :regularize!, :if => :changed?
  has_many :orders, inverse_of: :address
  has_many :orders_as_recipient, :class_name => 'Order', :foreign_key => :recipient_address_id,
                                 inverse_of: :recipient_address
  has_many :address_tags, inverse_of: :address
  has_many :memberships, inverse_of: :address
  has_many :flex_passes, inverse_of: :address
  has_and_belongs_to_many :productions
  has_one_attached :photo
  validates :photo, blob: { content_type: :image }, allow_blank: true

  # Stored size is card quality: the member ID card's photo panel is 319x581 px
  # at 300 dpi and wants at least 400 px on the short side (see
  # docs/manual/developer/membership-card-spec.md). Display variants stay small.
  PHOTO_STORED = [600, 800]
  PHOTO_LARGE = [150, 200]
  PHOTO_THUMB = [75, 100]

  accepts_nested_attributes_for :address_tags, :reject_if => proc { |attributes|
    attributes['tag_label'].blank?
  }, :allow_destroy => true
  before_save :set_search_name
  before_save :purge_duplicate_tags
  before_destroy :ensure_no_finalized_orders
  # Commit callbacks run last-declared first, and has_one_attached declares the
  # one that puts an uploaded photo into storage. Prepending this one makes it
  # run after that, when the photo is there to be resized.
  after_commit :cap_photo_resolution, prepend: true

  MAILLIST_STATUS = (
    REQUESTED, SAVED =
      "Requested", "Saved")

  SEARCHABLE_REGEXP = /[\d+\s+.!,]/

  # Characters that derail Namae's grammar entirely (a lone emoji anywhere
  # in the name makes it return zero results): pictographic symbols
  # (\p{So}), modifier symbols such as emoji skin tones (\p{Sk}), invisible
  # format characters such as the zero-width joiner (\p{Cf}), and emoji
  # variation selectors (U+FE00..U+FE0F, built from codepoints because they
  # are invisible). Stripped for parsing only — the stored full_name keeps
  # whatever the patron typed.
  NAME_NOISE_CHARS = (0xFE00..0xFE0F).map { |cp| [cp].pack('U') }.join.freeze
  NAME_NOISE_RE = /[\p{So}\p{Sk}\p{Cf}#{NAME_NOISE_CHARS}]/

  # A single letter, optionally followed by a period: "M" or "M.".
  MIDDLE_INITIAL_RE = /\A[[:alpha:]]\.?\z/
  COUPLE_RE = /\s(and|&)\s/i

  # Returns [full_name, first, middle, last]. middle is only ever a trailing
  # initial split off the given name; see split_middle_initial.
  def self.parse_name(full_name)
    if full_name.blank?
      ["", "", "", ""]
    else
      parseable = full_name.gsub(NAME_NOISE_RE, ' ').squish
      return ["", "", "", ""] if parseable.blank?

      names = Namae.parse(parseable)
      if names.any? && !lowercase_misparse?(names.first)
        primary_name = names.first
        secondary_name = names.length > 1 ? names.second : nil

        f_name = primary_name.given
        l_name = primary_name.family
        l_name = secondary_name.family if l_name.blank? && secondary_name&.family.present?

        # If there's a second name and it has the same last name, append its given name to the first name
        if secondary_name && secondary_name.family == l_name
          f_name += " and #{secondary_name.given}"
        end
        l_name = secondary_name.family if l_name.blank? && secondary_name&.family.present?
        if l_name.blank?
          l_name = f_name
          f_name = ""
        end
        [full_name, *split_middle_initial(f_name), l_name]
      else
        # Namae also chokes on parenthesized nicknames ("Kathleen (Kate)
        # Early"), surnames that collide with its title vocabulary
        # ("Paula Cantor", "Brian Pastor", "Bruce Elder") and all-lowercase
        # names ("jonathan b sands", see lowercase_misparse?). Fall back to a
        # naive last-token split rather than leaving the name blank.
        tokens = parseable.split
        if tokens.length == 1
          [full_name, "", "", tokens.first]
        else
          [full_name, *split_middle_initial(tokens[0..-2].join(" ")), tokens.last]
        end
      end
    end
  end

  # Namae reads lowercase words before the surname as a particle ("van",
  # "de"), so "jonathan b sands" comes back with no given name and
  # particle "jonathan b". Titled names ("Dr. Smith") also lack a given name
  # but have no particle, so they keep the Namae result.
  def self.lowercase_misparse?(name)
    name.given.blank? && name.particle.present?
  end
  private_class_method :lowercase_misparse?

  # Splits a trailing middle initial off a given name: "Alicia M" ->
  # ["Alicia", "M"]. Everything else stays whole in first: "Mary Ann",
  # couples ("John and Joyce", "John & Joyce") and initials-only given
  # names ("J. R. R."). Returns [first, middle].
  def self.split_middle_initial(given)
    tokens = given.to_s.split
    return [given.to_s, ""] if tokens.length < 2 || given.match?(COUPLE_RE)
    return [given.to_s, ""] if tokens.all? { |t| t.match?(MIDDLE_INITIAL_RE) }
    return [given.to_s, ""] unless tokens.last.match?(MIDDLE_INITIAL_RE)

    [tokens[0..-2].join(" "), tokens.last]
  end
  private_class_method :split_middle_initial

  # [first, last] for billing names (Stripe, recurring profiles): a middle
  # initial stays attached to first, as it was before middle_name was derived.
  def parse_full_name
    _, f_name, m_name, l_name = Address.parse_name(full_name)
    [[f_name, m_name].compact_blank.join(" "), l_name]
  end

  def set_full_name(full_name, first_name = nil, middle_name = nil, last_name = nil)
    if full_name.blank? then
      self.full_name = ""
      self.full_name = first_name if first_name.present?
      self.full_name += self.full_name.blank? ? last_name : " #{last_name}" if last_name.present?
    else
      self.full_name = full_name
    end
  end

  # First, middle and last name as the next save should store them. The parse
  # only recovers a trailing middle initial, so a stored middle_name is
  # knowledge from an import or LGL that the parse cannot rebuild: the parse
  # may add a middle name or split the stored one out of first_name, but it
  # never blanks it. Last name always comes from the parse.
  def derived_names
    _, first, middle, last = Address.parse_name(full_name)
    stored_middle = middle_name.to_s.strip
    if middle.blank? && stored_middle.present?
      suffix = " #{stored_middle}"
      first = first[0...-suffix.length].squish if first.downcase.end_with?(suffix.downcase)
      middle = stored_middle
    end
    { first_name: first, middle_name: middle.to_s, last_name: last }
  end

  def regularize!
    assign_attributes(derived_names)

    email.strip! unless email.nil?
    line1.strip! unless line1.nil?
    self.city = city.titlecase.strip unless city.nil?
    line2.strip! unless line2.nil?
    if !line1.nil? || !line2.nil? then
      parsed_address = StreetAddress::US.parse_address("#{line1}\n#{line2}")
      unless parsed_address.nil? then
        self.street_number = parsed_address.number
        self.street = parsed_address.street
        self.street_type = parsed_address.street_type
        self.unit = parsed_address.unit
        self.unit_prefix = parsed_address.unit_prefix
      end
    else
      self.street_number = nil
      self.street = nil
      self.street_type = nil
      self.unit = nil
      self.unit_prefix = nil
    end
    email.downcase! unless email.nil?
    street_number.upcase! unless street_number.nil?
    street.upcase! unless street.nil?
    street_type.upcase! unless street_type.nil?
    unit_prefix.upcase! unless unit_prefix.nil?
    self.search_name = name_as_searchable

    self
  end

  def find_original
    regularize!
    comparison_id = id.nil? ? -1 : id

    matches = Address.where(
      "search_name = :search_name and (email = :email #{' or email is null or email = \'\'' unless (email.blank? && street_number.blank?)}) and id <> :id", {
        :search_name => name_as_searchable, :id => comparison_id, :email => (email.blank? ? '' : email.strip)
      }
    )
    if matches.blank?
      # First names compare by first word only (NameMatch): middle initials
      # and couple suffixes vary between records of the same person. A blank
      # first name has no first word, so it keeps exact equality (and nil,
      # like SQL's `= NULL`, matches nothing).
      same_last_name = Address.where(
        "last_name = :last_name and (email = :email #{' or email is null or email = \'\'' unless (email.blank? && street_number.blank?)}) and id <> :id", {
          :last_name => last_name, :id => comparison_id, :email => (email.blank? ? '' : email.strip)
        }
      )
      matches = NameMatch.narrow(first_name, same_last_name, &:first_name) ||
                (first_name.nil? ? [] : same_last_name.where(first_name: first_name))
      if matches.blank?
        matches = Address.where("id <> :id AND street_number = :street_number AND street = :street AND city = :city and search_name = :search_name #{'and (email = \'\' or email is null)' if email.present?}",
                                { :id => comparison_id, :street_number => street_number, :street => street,
                                  :city => city, :search_name => name_as_searchable })
        if matches.blank?
          matches = Address.where("id <> :id and search_name = :search_name and street_number is null and street is null and city is null and (email = '' or email is null)",
                                  { :id => comparison_id, :search_name => name_as_searchable })
        end
      end
    end
    if matches.nil?
  nil
else
  matches.select do |a|
      id.nil? || (a.id < id)
    end.sort! { |a, b| a.id <=> b.id }.first
end
  end

  def customer?
    !placeholder?
  end

  def ensure_no_finalized_orders
    return unless orders.reload.any?

    errors.add(:base, 'Cannot delete an address associated with orders.')
    throw(:abort)
  end

  def update_from(newer)
    self.email = newer.email if newer.email.present?
    self.first_name = newer.first_name if newer.first_name.present?
    self.middle_name = newer.middle_name if newer.middle_name.present?
    self.last_name = newer.last_name if newer.last_name.present?
    self.full_name = newer.full_name if newer.full_name.present?
    self.line1 = newer.line1 if newer.line1.present?
    self.line2 = newer.line2 if newer.line2.present?
    self.city = newer.city if newer.city.present?
    self.state = newer.state if newer.state.present?
    self.zipcode = newer.zipcode if newer.zipcode.present?
    self.phone = newer.phone if newer.phone.present?
    self.vip ||= newer.vip?
    self.placeholder ||= newer.placeholder?
    self.donor_tier_for_last_fiscal_year = newer.donor_tier_for_last_fiscal_year if newer.donor_tier_for_last_fiscal_year.present?
    self.donor_tier_for_current_fiscal_year = newer.donor_tier_for_current_fiscal_year if newer.donor_tier_for_current_fiscal_year.present?
    newer.address_tags.each do |tag|
      existing_tag = address_tags.select do |t|
        (t.tag_label == tag.tag_label) && (t.theater_id == tag.theater_id)
      end.first
      if existing_tag.nil?
        address_tags << tag
      else
        existing_tag.tag_value = tag.tag_value
        existing_tag.theater = tag.theater
      end
    end
    photo.attach(newer.photo.blob) if !photo.attached? && newer.photo.attached?
  end

  # For unsaved records: returns the existing original (with this record's
  # data folded onto it) when one exists, otherwise self. Lets creation
  # paths (imports, gift recipients) adopt an existing patron instead of
  # persisting a duplicate.
  def fold_into_original
    return self unless new_record?

    original = find_original
    return self if original.nil?

    original.update_from(self)
    original
  end

  # clear_lgl_review: true only for merges staff choose on the Customers page;
  # automatic merges leave review tags as update_from carries them.
  #
  # Every merge, staff or automatic, then queues a delayed MERGE_TRIGGER
  # LglSyncAddressJob for the keeper when LGL is enabled and the keeper ends
  # with an LGL ID (its own or the purged record's), so LGL's external id stops
  # naming the purged id (LglLinkable#enqueue_lgl_merge_sync).
  def merge_and_purge(from_address, clear_lgl_review: false)
    Rails.logger.debug("Merging address ##{from_address.id} into ##{id}")
    # update_from copies from_address's tags over the keeper's tags with the
    # same label, so a second LGL ID would silently replace the keeper's.
    # Remember the one about to be lost and flag it for a human to merge in LGL.
    lost_lgl_id = conflicting_lgl_id(from_address)
    Address.transaction do
      update_from(from_address)
      from_address.orders.update_all(address_id: id)
      from_address.orders_as_recipient.update_all(recipient_address_id: id)
      from_address.memberships.update_all(address_id: id)
      from_address.flex_passes.update_all(address_id: id)
      # Address has no has_many for these, but they carry address_id FKs that
      # would dangle once from_address is destroyed: MembershipLineItem
      # validates address presence, CreditCardPayment reads its address on
      # re-processing, and Pledge (RecurringProfile) validates address on
      # every PayPal IPN save.
      LineItem.where(address_id: from_address.id).update_all(address_id: id)
      Payment.where(address_id: from_address.id).update_all(address_id: id)
      Pledge.where(address_id: from_address.id).update_all(address_id: id)
      new_production_ids = from_address.production_ids - production_ids
      productions << Production.where(id: new_production_ids) unless new_production_ids.empty?
      from_address.productions.clear
      save!
      # A staff merge resolves any LGL Review either record carried; automatic
      # merges keep it for a person to see. LGL tags only exist under a default
      # theater, and clear_lgl_review! raises without one.
      clear_lgl_review! if clear_lgl_review && Theater.default_theater
      lgl_review!(LglLinkable.also_constituent_reason(lost_lgl_id, merge_in_lgl: true)) if lost_lgl_id
      from_address.reload
      # update_from re-parented every tag the keeper lacked; whatever remains
      # on from_address duplicates a tag already on the keeper.
      from_address.address_tags.destroy_all
      from_address.destroy!
    end
    enqueue_lgl_merge_sync
  end

  def self.purge_matched_duplicates
    Address.transaction do
      candidates = Address.where("not exists (select id from orders where orders.address_id = addresses.id)")
      candidates.each { |a| a.destroy unless a.find_original.nil? }
    end
  end

  def self.update_address_from_csv(csv_file)
    header_required = true
    last_id = -1
    index = {}
    CSV.foreach(csv_file) do |row|
      if header_required
        header_required = false
        index = {
          :address_id => row.index("Client Patron ID"),
          :full_name => row.index("Full Name"),
          :line1 => row.index("Address 1"),
          :line2 => row.index("Address 2"),
          :city => row.index("City"),
          :state => row.index("State"),
          :prefix => row.index("Prefix"),
          :zipcode => row.index("Zip"),
          :zip4 => row.index("Zip4")
        }
      else
        new_id = row[index[:address_id]].to_i
        case
        when new_id < last_id
          raise "Import file must be sorted by Client Patron ID for effective purging"
        when new_id > last_id
          begin
            new_address = Address.find(new_id)
            new_address.full_name = row[index[:full_name]]
            new_address.line1 = row[index[:line1]]
            new_address.line2 = row[index[:line2]]
            new_address.city = row[index[:city]]
            new_address.state = row[index[:state]]
            new_address.prefix = row[index[:prefix]]
            zip = row[index[:zipcode]]
            zip = zip + '-' + row[index[:zip4]] if row[index[:zip4]].present?
            new_address.zipcode = zip
            original = new_address.find_original
            if original.nil?
              Rails.logger.info("Updating info on address ##{new_address.id}")
              new_address.save!
            else
              Rails.logger.info("Merge/Purge on address ##{new_address.id} into ##{original.id}")
              original.merge_and_purge(new_address)
            end
          rescue ActiveRecord::RecordNotFound
            Rails.logger.info("Could not locate address ##{new_id}")
          end
        end
        last_id = new_id
      end
    end
  end

  def field_changed_after?(field_name, change_time)
    if change_time.nil?
      true
    else
      audits.select { |audit| audit.created_at > change_time unless audit.created_at.nil? }.each do |revision|
        revision.audited_changes.each_key do |fld|
          return true if fld == field_name.to_s
        end
      end
      false
    end
  end

  def customer_tag(order = nil)
    attendance_code = revenue_collected(18.months.ago).truncate.to_s.reverse.rjust(4, '0')
    attendance_code += performances_attended(18.months.ago).size.to_s.reverse.rjust(2, '0')
    attendance_code += "A" if is_donor?
    attendance_code += "M" if is_current_member?
    attendance_code
  end

  # Members are patrons with an Active membership bought through an order.
  # Holders of a staff-issued library pass (no order) are deliberately not
  # members here or in active_memberships, nor in the reports built on them.
  def is_current_member?
    !MembershipLineItem.joins(:order, :membership).references(:order, :membership).where(
      "orders.address_id = :address_id AND memberships.status = :active", address_id: id, active: Membership::ACTIVE
    ).empty?
  end

  def active_memberships
    orders.select { |o| (o.is_a? MembershipOrder) && !o.membership.nil? && (o.membership.status == Membership::ACTIVE) }.map { |o| o.membership }
  end

  def current_membership
    active_memberships.first
  end

  def has_finalized_orders?
    !orders.none? { |o| o.finalized? }
  end

  def self.export_addresses_as_csv(addresses, filename)
    csv_string = FasterCSV.generate do |csv|
      csv << [:id, :first_name, :last_name, :street_number, :street, :street_type, :unit, :unit_prefix, :zipcode,
              :customer_tag]

      addresses.each do |r|
        csv << [r.id, r.first_name, r.last_name, r.street_number, r.street, r.street_type, r.unit, r.unit_prefix,
                r.zipcode, r.customer_tag]
      end
    end
    File.open(filename, "w") do |the_file|
      the_file.puts csv_string
    end
  end

  def contactable?
    line1.present? || email.present?
  end

  # An address mail can actually reach: not a placeholder (box office walk-up)
  # and an email with an @. The same test PerformanceBroadcast#recipient_orders
  # makes in SQL.
  def real_email?
    !placeholder? && email.present? && email.include?('@')
  end

  def current_member?
    is_current_member?
  end

  def is_current_flex_pass_holder?
    orders.select { |o| (o.is_a? FlexPassOrder) && o.flex_pass_line_item.flex_pass.available? }.count > 0
  end

  def has_flex_pass?
    FlexPassLineItem.joins(:order, :flex_pass).exists?(
      ['orders.address_id = :address_id AND flex_passes.active = :active', { address_id: id, active: true }]
    )
  end

  # @todo Flex pass programs can't be hard coded.
  def flex_pass_candidate?
    if !has_flex_pass?
      recent_orders = orders.select { |o| o.created_at > 1.year.ago }
      total_spent = recent_orders.sum { |o| o.total_paid }
      num_paid_tickets = recent_orders.sum { |o| o.total_paid > 0 ? o.number_of_tickets : 0 }
      candidate = recent_orders.size > 2 && total_spent / num_paid_tickets > 20
    else
      candidate = false
    end
    candidate
  end

  def first_time_paying?(current_order)
    orders.none? { |o| (o.id != current_order.id) && o.settled? }
  end

  # Payments on settled orders this address owns (orders.address_id), processed
  # since since_when. Gift orders where this address is only the recipient
  # (orders.recipient_address_id) do not count, matching performances_attended.
  # The order's address is the authority, not payments.address_id (set only by
  # CreditCardPayment).
  def revenue_collected(since_when = 18.months.ago)
    Payment.joins(:order).where(orders: { address_id: id, status: Order::SETTLED_STATUSES })
           .where(payments: { processed_on: since_when.. }).sum(:amount)
  end

  def performances_attended(since_when = 5.years.ago)
    TicketOrder.includes(:performance).joins(:performance).where("orders.address_id = ? and orders.status = ? and performances.performance_date >= ? and performances.performance_date <= ?",
                                                                 id, Order::FULFILLED, since_when, Date.current)
  end

  def orders_processed(for_theaters = nil)
    if for_theaters.nil?
      TicketOrder.attending.where(orders: { address_id: id }).count
    else
      TicketOrder.attending.where("orders.address_id = ? and orders.performance_id in (select id from performances where production_id in (select id from productions where theater_id in (?)))",
                                  id, for_theaters).count
    end
  end

  def is_donor?
    most_recent_donation_tier.present?
  end

  def most_recent_donation_tier
    donor_tier_for_current_fiscal_year.presence || donor_tier_for_last_fiscal_year
  end

  # Earns the heart icon on box office receipts: has an LGL tier for the current
  # or last fiscal year that the install has not excluded (littlegreenlight:
  # donor_flag_excluded_tiers). Uses only the tier list, so it works whatever
  # the LGL sync mode is.
  def flagged_donor?
    excluded_tiers = Lgl.settings.donor_flag_excluded_tiers
    [donor_tier_for_current_fiscal_year, donor_tier_for_last_fiscal_year].any? do |tier|
      tier.present? && excluded_tiers.exclude?(tier)
    end
  end

  def to_s
    "#{full_name} <#{email}>"
  end

  def last_attendance_date
    TicketOrder.joins(:performance).where(address_id: id).maximum('performances.performance_date')
  end

  def productions_attended(start_date = 25.years.ago.to_date, end_date = Date.current)
    Production.joins(:performances => :orders).references(:orders).where("orders.address_id = :address_id and orders.status in (:attended_status) and performances.performance_date between :start_date AND :end_date",
                                                                         address_id: id,
                                                                         start_date: start_date,
                                                                         end_date: end_date,
                                                                         attended_status: Order::ATTENDING_STATUSES).distinct
  end

  def theaters_attended(start_date = 25.years.ago.to_date, end_date = Date.current)
    Theater.joins(:productions => [:performances => :orders]).references(:orders).where("orders.address_id = :address_id and orders.status in (:attended_status) and performances.performance_date between :start_date AND :end_date",
                                                                                        address_id: id,
                                                                                        start_date: start_date,
                                                                                        end_date: end_date,
                                                                                        attended_status: Order::ATTENDING_STATUSES).distinct
  end

  def number_of_productions_attended(start_date = 25.years.ago.to_date, end_date = Date.current)
    productions_attended(start_date, end_date).size
  end

  def names_of_productions_attended(start_date = 25.years.ago.to_date, end_date = Date.current)
    productions_attended(start_date, end_date).pluck(:name)
  end

  def number_of_theaters_attended(start_date = 25.years.ago.to_date, end_date = Date.current)
    theaters_attended(start_date, end_date).size
  end

  def names_of_theaters_attended(start_date = 25.years.ago.to_date, end_date = Date.current)
    theaters_attended(start_date, end_date).pluck(:name)
  end

  def external_id(theater_ids)
    # The label is matched whatever its capitals, as tag lookups elsewhere do.
    found = address_tags.select do |tag|
      theater_ids.include?(tag.theater_id) && tag.tag_label.to_s.strip.casecmp?(AddressTag::EXTERNAL_ID)
    end
    if found.empty?
      ""
    else
      found[0].tag_value
    end
  end

  def purge_duplicate_tags
    unique_tags = address_tags.map do |a|
      { tag_label: a.tag_label, tag_value: a.tag_value, theater_id: a.theater_id }
    end.uniq
    unique_tags.each do |tag|
      save_me = true
      address_tags.each do |address_tag|
        next unless { tag_label: address_tag.tag_label, tag_value: address_tag.tag_value,
             theater_id: address_tag.theater_id }.eql?(tag)
        address_tags.delete(AddressTag.find(address_tag.id)) unless save_me
        save_me = false
      end
    end
  end

  def self.unattached; end

  def self.delete_unattached
    unassociated = Address.where("addresses.id not in (select address_id from orders union select address_id from addresses_productions)")
    unassociated.each do |address|
      if !address.vip? && !address.placeholder? && address.address_tags.empty? && address.updated_at < Time.now - 1.week
        address.destroy
      end
    end
  end

  protected

  def set_search_name
    self.search_name = full_name.gsub(/[\d+\s+.!,]/, '').upcase
    self.last_first_name = "#{last_name}#{first_name}#{middle_name}".gsub(/[\d+\s+.!,]/, '').upcase
  end

  private

  def name_as_searchable
    full_name.gsub(SEARCHABLE_REGEXP, '').upcase
  end

  def cap_photo_resolution
    return unless photo.attached?
    return if photo.blob.metadata['capped']

    original_blob = photo.blob
    Tempfile.create(['photo_src', ".#{original_blob.filename.extension}"]) do |src|
      src.binmode
      original_blob.download { |chunk| src.write(chunk) }
      src.flush

      result = ImageProcessing::Vips
               .source(src.path)
               .resize_to_limit(*PHOTO_STORED)
               .convert('jpeg')
               .call

      begin
        new_blob = ActiveStorage::Blob.create_and_upload!(
          io: result,
          filename: "#{File.basename(original_blob.filename.to_s, '.*')}.jpg",
          content_type: 'image/jpeg',
          metadata: { 'capped' => true }
        )
        photo.attach(new_blob)
      ensure
        result.close
        result.unlink
      end
    end
  end
end

# MyEmma code

class Address
  def self.sync_ids_to_my_emma
    members = MyEmma::Member.all
    members.each do |m|
      next unless m.email.present?
      a = Address.find_by(email: m.email)
      unless a.nil? || a.email.blank? || m.remoteid.eql?(a.id.to_s)
        m.remoteid = a.id.to_s
        m.save
      end
    end
  end
end
