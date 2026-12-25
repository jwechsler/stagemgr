#
#  Basic utility routines to create/export data for TRG / direct mail uses
#
class MailingList < Report
  TRG_IMPORT_HEADERS = %i[Segment Season Title FirstName LastName FullName CompanyName Email Address1 Address2
                          Address3 City State Zip HomePhone BusinessPhone ClientPatronID StagemgrPatronID]

  # :ClientPatronID is the patron's External ID, the id a theater keeps for
  # them in its own system. In a theater user's file (see
  # Report#external_id_theater_ids): for a row about a production or a
  # theater, that theater's External ID; for any other row, the one tagged
  # against any of theater_ids, the reporting user's theaters. In a file for
  # box office staff or an administrator it is the stagemgr patron id.
  # :StagemgrPatronID is always populated with address.id.
  attr_reader :theater_ids

  def initialize(reporting_user_id = nil, theater_ids: [])
    super(TRG_IMPORT_HEADERS, reporting_user_id)
    @theater_ids = Array(theater_ids).map(&:to_i)
    @data = {}
    @data['ALL'] = []
    @data['MEM'] = []
    @data['STB'] = []
    @data['EMA'] = []
    @data['REN'] = []
    @data['CMP'] = []
    @data['LST'] = []
    @data['DON'] = []
    @processed_addresses = {}
  end

  def extract_addresses_from_ticket_orders(orders, allow_email_export = false, email_attendees = nil)
    order_set = orders.select { |o| !o.performance.nil? && !o.performance.production.nil? }.to_set
    email_attendees || {}
    order_set.each do |order|
      consolidation_code = order.performance.production.theater.producing? ? 'ALL' : 'REN'
      buyer_type = if order.paid_with_membership?
                     'MEM'
                   elsif order.all_tickets_complimentary?
                     'CMP'
                   else
                     'STB'
                   end
      add_hash_to_data(consolidation_code, order.address, order.performance.production, buyer_type,
                       order.performance.performance_date, allow_email_export, email_attendees)
    end
  end

  def extract_production_attendees(production, allow_email_export = false, email_attendees = nil)
    attendees = production.addresses
    attendees.each do |address|
      consolidation_code = production.theater.producing? ? 'ALL' : 'REN'
      add_hash_to_data(consolidation_code, address, production, consolidation_code, production.closing_at + 1.day,
                       allow_email_export, email_attendees)
    end
  end

  # Instance wrapper that threads the report's External ID context into the
  # class-level builder. Prefer this form from inside MailingList subclasses
  # so :ClientPatronID is consistently populated from the right theater
  # scope: row_theater_id is the theater of the production or theater the
  # row is about, when it has one.
  def mailing_hash_from_buyer(address, allow_email_export = false, row_theater_id = nil)
    hash = MailingList.mailing_hash_from_buyer(address, allow_email_export,
                                               external_id_theater_ids(row_theater_id || theater_ids))
    # Staff files identify the patron by the stagemgr id in both id columns.
    hash[:ClientPatronID] = address.id if reported_by_staff?
    hash
  end

  def self.mailing_hash_from_buyer(address, allow_email_export = false, theater_ids = [])
    Hash[FirstName: address.first_name, LastName: address.last_name,
         FullName: address.full_name, CompanyName: '',
         Address1: address.line1,
         Address2: address.line2, Address3: '',
         City: address.city, State: address.state,
         Zip: address.zipcode,
         Email: (allow_email_export ? address.email : ''),
         HomePhone: address.phone, BusinessPhone: '',
         ClientPatronID: client_patron_id_for(address, theater_ids),
         StagemgrPatronID: address.id ]
  end

  # Patron's id in the theater's external system (TRG, etc.), looked up via
  # AddressTag. Empty string when no external mapping is tagged for any of
  # the given theaters.
  def self.client_patron_id_for(address, theater_ids)
    ext = address.external_id(Array(theater_ids))
    ext.to_s.strip
  end

  private

  # adds address information to the data hash.  Only does so once per address_id
  def add_hash_to_data(consolidation_code, address, production, buyer_type, performance_date, allow_email_export,
                       members_by_email)
    @processed_addresses[production.id] = Set.new if @processed_addresses[production.id].nil?
    return if @processed_addresses[production.id].include?(address.id)

    season_tag = production.season.to_i
    hash = mailing_hash_from_buyer(address, allow_email_export, production.theater_id)
    if !hash[:Email].nil? && !(allow_email_export || members_by_email.key?(hash[:Email].downcase))
      hash[:Email] = nil
    end
    # :Title in TRG Arts is the segment title — the descriptive label for
    # the per-row list segment, not the patron's personal salutation.
    hash[:Title] = production.name
    hash[:Season] = season_tag
    hash[:AttendedOn] = performance_date

    data[consolidation_code] << hash
    theater_hash = hash.dup
    theater_hash[:Title] = "#{production.theater.name} Attendee"
    data[consolidation_code] << theater_hash.dup
    theater_hash[:Season] = ''
    data[consolidation_code] << theater_hash
    data[buyer_type] << hash unless buyer_type.nil?
    @processed_addresses[production.id] << address.id
  end
end
