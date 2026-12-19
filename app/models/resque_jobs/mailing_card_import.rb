require 'csv'

# Imports mailing list signup cards: one contact per row, matched by email,
# then folded into an existing customer when one matches, marked as an
# attendee of the production and added to its MyEmma list. A file missing any
# of HEADERS is refused before anything is imported. Each row imports in its
# own transaction; the result file mirrors the upload with an Error column,
# and the uploader is emailed it when a row failed.
class MailingCardImport < ImportIssuesReport
  include NotifyOnCompletion

  # Matched ignoring case and surrounding whitespace (ImportHeaders); all
  # required. Address2 and Address3 are not imported.
  HEADERS = %w[FirstName LastName FullName Address1 Address2 Address3 City State Zip Email HomePhone].freeze
  RESULT_PREFIX = 'mailing_card_import_results'.freeze

  @queue = :import

  def self.perform(filestore_id, production_id)
    filestore = FileStore.find(filestore_id)
    return if refused_for_missing_headers?(filestore, HEADERS, HEADERS)

    problems = ImportIssuesReport.new([], filestore.user_id)
    import_file(filestore, production_id, problems)
    fs = problems.create(import_name: filestore.file_name, result_prefix: RESULT_PREFIX)
    notify_user_on_completion(fs) if fs && problems.any_issues?
  end

  def self.import_file(filestore, production_id, problems)
    production = Production.find(production_id) unless production_id == 0
    filestore.notes = "Importing #{production.name + ' ' unless production.nil?}attendees..."
    filestore.save
    total, merged = import_rows(filestore, production, problems)
    filestore.notes = "Imported #{total} contacts, merged #{merged} as attendees#{' ' + production.name unless production.nil?}."
    filestore.save
  rescue StandardError => e
    log_error(e)
    filestore.notes = "Error: #{e.message}"
    filestore.save
  end

  # Returns [rows read, rows matched to or merged into an existing customer].
  def self.import_rows(filestore, production, problems)
    total = 0
    merged = 0
    CSV.foreach(filestore.path, headers: true, header_converters: ImportHeaders.converter(HEADERS)) do |row|
      total += 1
      begin
        merged += 1 if import_and_enroll(row, production)
        problems.add_problem_row(row: row.to_h, message: nil)
      rescue StandardError => e
        log_error(e)
        problems.add_problem_row(row: row.to_h, message: ImportIssuesReport.format_exception(e))
      end
    end
    [total, merged]
  end

  # Imports the row, then adds the saved contact to the production's MyEmma
  # list once its transaction has committed. Returns true when merged.
  def self.import_and_enroll(row, production)
    address, is_merged = Address.transaction { import_row(row, production) }
    Resque.enqueue(AddAddressToMyEmmaJob, address.id, production&.id || 0) if address
    is_merged
  end

  # A row that yields no name is skipped. Returns [saved address, merged?],
  # or nil when skipped.
  def self.import_row(row, production)
    a = existing_contact(row['Email']) || Address.new
    a.first_name = row['FirstName']
    a.last_name = row['LastName']
    a.full_name = full_name(a, row)
    return if a.full_name.blank?

    apply_contact(a, row)
    merge_check = a.find_original
    is_merged = !a.new_record? || !merge_check.nil?
    a.save!
    a.productions << production unless production.nil?
    if merge_check.nil?
      a.save!
      return [a, is_merged]
    end

    merge_check.merge_and_purge(a)
    [merge_check, is_merged]
  end

  # The customer already holding this email. A blank email matches nobody:
  # looked up as is, it would find some customer who has no email on file.
  def self.existing_contact(email)
    Address.find_by(email: email.strip) if email.present?
  end

  # FullName when given, otherwise FirstName and LastName joined.
  def self.full_name(address, row)
    return row['FullName'] if row['FullName'].present?

    name = ''
    name = address.first_name if address.first_name.present?
    name += " #{address.last_name}" if address.last_name.present?
    name
  end

  # Cells left blank keep the contact's current value; the email is only
  # filled in when the contact has none.
  def self.apply_contact(address, row)
    address.line1 = row['Address1'] if row['Address1'].present?
    address.city = row['City'] if row['City'].present?
    address.state = row['State'] if row['State'].present?
    address.zipcode = row['Zip'] if row['Zip'].present?
    address.email = row['Email'] if address.email.blank?
    address.phone = row['HomePhone'] if row['HomePhone'].present?
  end

  def self.log_error(error)
    Rails.logger.error error.message
    error.backtrace&.each { |line| Rails.logger.error line }
  end
end
