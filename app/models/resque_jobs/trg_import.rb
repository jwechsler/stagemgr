require 'csv'

# Imports a TRG Arts attendee/NCOA list: one contact per row, folded into an
# existing customer when one matches, and optionally marked as an attendee of
# a production. A file missing any of HEADERS is refused before anything is
# imported. Each row imports in its own transaction; the result file mirrors
# the upload with an Error column, and the uploader is emailed it when a row
# failed.
class TrgImport < ImportIssuesReport
  include NotifyOnCompletion

  # Matched ignoring case and surrounding whitespace (ImportHeaders); all required.
  HEADERS = %w[FirstName LastName Prefix FullName Address City StateCode PostalCode Zip4 EmailAddress1
               HomePhone].freeze
  RESULT_PREFIX = 'trg_import_results'.freeze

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

  # Returns [rows read, rows merged into an existing customer].
  def self.import_rows(filestore, production, problems)
    total = 0
    merged = 0
    CSV.foreach(filestore.path, headers: true, header_converters: ImportHeaders.converter(HEADERS)) do |row|
      total += 1
      begin
        is_merged = Address.transaction { import_row_merged?(row, production) }
        merged += 1 if is_merged
        problems.add_problem_row(row: row.to_h, message: nil)
      rescue StandardError => e
        log_error(e)
        problems.add_problem_row(row: row.to_h, message: ImportIssuesReport.format_exception(e))
      end
    end
    [total, merged]
  end

  # A row with neither LastName nor FullName is skipped. Returns true when the
  # row was merged into an existing customer.
  def self.import_row_merged?(row, production)
    return false if row['LastName'].blank? && row['FullName'].blank?

    a = build_address(row)
    merge_check = a.find_original
    a.save!
    a.productions << production unless production.nil?
    if merge_check.nil?
      a.save!
    else
      merge_check.merge_and_purge(a)
    end
    !merge_check.nil?
  end

  def self.build_address(row)
    a = Address.new
    a.first_name = row['FirstName']
    a.last_name = row['LastName']
    a.full_name = full_name(row)
    a.prefix = row['Prefix']
    a.line1 = row['Address']
    a.city = row['City']
    a.state = row['StateCode']
    a.zipcode = zipcode(row)
    a.phone = row['HomePhone']
    a.email = row['EmailAddress1']
    a
  end

  # FullName when given, otherwise FirstName and LastName joined.
  def self.full_name(row)
    return row['FullName'] if row['FullName'].present?

    [row['FirstName'], row['LastName']].compact_blank.join(' ')
  end

  # PostalCode, with Zip4 appended when both are given. A Zip4 on its own is
  # not a zip code and is dropped.
  def self.zipcode(row)
    return if row['PostalCode'].blank?

    [row['PostalCode'], row['Zip4']].compact_blank.join('-')
  end

  def self.log_error(error)
    Rails.logger.error error.message
    error.backtrace&.each { |line| Rails.logger.error line }
  end
end
