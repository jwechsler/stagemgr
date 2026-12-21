require 'csv'

# LglDonorImport loads donor tiers from a Little Green Light export (the
# scheduled LGL saved report or a manual upload on the Imports page). The file
# needs three columns, matched case-insensitively:
#
#   'External constituent ID'  the Stagemgr address id; the main match key
#   'TG Tier Last Fiscal'      donor tier for the previous fiscal year
#   'TG Tier This Fiscal'      donor tier for the current fiscal year
#
# and may have a fourth, 'LGL Constituent ID'. When a row's External
# constituent ID is blank or a number that matches no customer, that LGL id is
# looked up in the customers' LGL ID tags (Lgl::Reconciler.tagged_addresses):
# one tagged customer is matched as usual and also counted as matched by LGL
# ID; several make an error row (they should be merged). When no customer
# carries the LGL id but it has a several-matches LGL Review
# (Lgl::ReviewList.several_matches_addresses), the row is an :in_review error
# naming the customers waiting to be merged. Otherwise, or with no usable LGL
# id, the row stays as it would be without the fallback (skipped when the
# External constituent ID is blank, an error when it matches no customer). An
# External constituent ID that is not a number never falls back.
#
# Each matched row sets both tiers (blank cells clear them). The import never
# creates, merges or renames customers.
#
# Spouses: once the rows have loaded and when LGL is enabled,
# Lgl::SpouseDonorLevels lists every LGL constituent with its relationships
# (one paged search, a few requests) and, for each row with a numeric LGL id
# and a level, gives the customer of each linked Spouse/Partner the donor's
# two tiers, unless that customer had a row of their own (their own row wins)
# or an earlier donor's spouse pass already set them (file order). A spouse
# that is only a name in LGL is ignored. A spouse with no customer goes to
# matching with the rows below. If that pass stops on an error (LGL error,
# rate limit, network), absent customers are NOT cleared this run, and the
# summary and email say so.
#
# Otherwise, once the whole file has loaded, every customer with a tier who
# was not in the file (nor given one as a spouse) has both tiers cleared, so
# the file is the complete list of current donors.
#
# Organisations are never synced. The file has no is-organisation column, so
# a row without an External constituent ID whose LGL id LGL matching has found
# to be an organisation (Lgl::KnownOrganisations) is skipped and counted as
# :organisation, and is neither a blank-id row nor sent to matching. An
# organisation is recognised from the nightly run after matching first saw it.
#
# Other rows without an External constituent ID that no LGL ID tag resolves
# (constituents not yet copied into Stagemgr, and organisations matching has
# not seen yet) are skipped and only counted. The LGL ids of those skipped rows,
# of the unmatched ones and of spouses with no customer are handed, once the
# file has loaded and when LGL is enabled, to one LglBackfillLinks match job,
# which matches them to EXISTING customers only: each is linked (one email +
# last name match) or reviewed (several), an organisation is remembered and
# never linked, and a constituent with no customer is never created by the
# import (email-only names would become junk customers; the poll and
# `rake lgl:replicate` create). Whatever it links gets its tiers on the next
# nightly import, and the donors and spouses it cannot place are listed on the
# LGL Sync page (Lgl::UnplacedDonors); an import with no ids to send empties
# that list.
#
# The result file lists only the rows that have an entry in the Error column
# (an id that is not a number, a number that matches no customer and whose LGL
# id no tag resolves, an LGL id tagged on several customers, an LGL id waiting
# on an LGL Review merge, or a failed save); these are the rows counted as
# errors. It has the upload's own columns plus Error and is created only when
# some row has an error. When the import finishes, the uploader (the supervisor-notifications
# user for the nightly LGL run) is always emailed the counts, with the result
# file attached when there is one.
class LglDonorImport < ImportIssuesReport
  include LoggedJob

  ID_HEADER = 'External constituent ID'.freeze
  LAST_HEADER = 'TG Tier Last Fiscal'.freeze
  CURRENT_HEADER = 'TG Tier This Fiscal'.freeze
  REQUIRED_HEADERS = [ID_HEADER, LAST_HEADER, CURRENT_HEADER].freeze
  LGL_ID_HEADER = 'LGL Constituent ID'.freeze
  KNOWN_HEADERS = (REQUIRED_HEADERS + [LGL_ID_HEADER]).freeze
  CSV_OPTIONS = { encoding: 'bom|utf-8' }.freeze
  CLEAR_BATCH_SIZE = 1000
  TIER_COLUMNS = %i[donor_tier_for_last_fiscal_year donor_tier_for_current_fiscal_year].freeze
  ROW_MESSAGES = {
    bad_id: "#{ID_HEADER} is not a number",
    unmatched: "No customer with this #{ID_HEADER}"
  }.freeze
  # Outcomes whose LGL id goes to LGL matching: the tag fallback found nobody.
  MATCHING_OUTCOMES = %i[blank_id unmatched].freeze
  # A run with any of these above zero (or any error) sends the completion
  # email; rows read and rows unchanged alone do not.
  REPORTED_COUNTS = %i[updated cleared blank_id organisation by_lgl_id sent_to_matching spouse_updated
                       cleared_absent spouses_not_checked].freeze

  @queue = :import

  def self.perform(filestore_id)
    filestore = FileStore.find(filestore_id)
    filestore.notes = 'Importing Donor Levels...'
    filestore.save
    columns = header_columns(filestore)
    problems = ImportIssuesReport.new([], filestore.user_id)
    counts = import_rows(filestore, columns, problems)
    filestore.notes = summary(counts)
    filestore.save
    notify_uploader(filestore, counts, write_results(filestore, problems))
  end

  # Maps each required header, and the optional LGL id header (nil when the
  # file lacks it), to the file's own spelling of it.
  def self.header_columns(filestore)
    header_row = CSV.open(filestore.path, **CSV_OPTIONS, &:shift) || []
    # First column wins when two clean to the same header, as in every import.
    lookup = header_row.compact.each_with_object({}) do |header, found|
      found[ImportHeaders.canonical(header, KNOWN_HEADERS)] ||= header
    end
    missing = ImportHeaders.missing(lookup.keys, REQUIRED_HEADERS)
    refuse_missing_headers(filestore, missing) if missing.any?

    REQUIRED_HEADERS.index_with { |name| lookup[name] }.merge(LGL_ID_HEADER => lookup[LGL_ID_HEADER])
  end

  # Raises so the job stops before any donor tier is set or cleared.
  def self.refuse_missing_headers(filestore, missing)
    message = ImportHeaders.missing_message(missing)
    filestore.notes = "Error: #{message}"
    filestore.save
    raise ArgumentError, message
  end

  def self.import_rows(filestore, columns, problems)
    counts = Hash.new(0)
    seen_ids = Set.new
    unplaced_lgl_ids = Set.new
    donors = []
    CSV.foreach(filestore.path, headers: true, **CSV_OPTIONS) do |row|
      counts[:rows] += 1
      outcome, message, by_lgl_id = import_row(row, columns, seen_ids)
      counts[outcome] += 1
      counts[:by_lgl_id] += 1 if by_lgl_id
      unplaced_lgl_ids << lgl_id(row, columns) if MATCHING_OUTCOMES.include?(outcome)
      donors << donor(row, columns)
      problems.add_problem_row(row: row.to_h, message: message) if message
    end
    finish_import(counts, donors.compact, seen_ids, unplaced_lgl_ids)
  end

  # The spouse pass, then clearing absent customers (skipped when the spouse
  # pass failed) and sending the unplaced LGL ids to matching.
  def self.finish_import(counts, donors, seen_ids, unplaced_lgl_ids)
    spouses = Lgl::SpouseDonorLevels.call(donors, seen_ids: seen_ids)
    counts.merge!(spouses.counts)
    seen_ids.merge(spouses.seen_ids)
    unplaced_lgl_ids.merge(spouses.unplaced_lgl_ids)
    if spouses.failed?
      counts[:spouses_not_checked] = 1
    else
      counts[:cleared_absent] = clear_absent(seen_ids)
    end
    counts[:sent_to_matching] = send_to_matching(unplaced_lgl_ids.to_a.compact)
    counts
  end

  # The row as a spouse-pass donor, or nil without a numeric LGL id.
  def self.donor(row, columns)
    lgl_id = lgl_id(row, columns)
    return nil if lgl_id.nil?

    Lgl::SpouseDonorLevels::Donor.new(lgl_id: lgl_id, last_tier: tier(row, columns[LAST_HEADER]),
                                      current_tier: tier(row, columns[CURRENT_HEADER]))
  end

  def self.import_row(row, columns, seen_ids)
    raw_id = row[columns[ID_HEADER]].to_s.strip
    return import_blank_id(row, columns, seen_ids) if raw_id.empty?
    return outcome_with_message(:bad_id) unless raw_id.match?(/\A\d+\z/)

    address = Address.find_by(id: raw_id.to_i, placeholder: [false, nil])
    return import_by_lgl_id(row, columns, seen_ids, outcome_with_message(:unmatched)) if address.nil?

    [apply_row(address, row, columns, seen_ids), nil]
  rescue StandardError => e
    Rails.logger.error("LglDonorImport: row failed - #{e.message}")
    [:error, ImportIssuesReport.format_exception(e)]
  end

  # A row without an External constituent ID: :organisation (skipped) when
  # its LGL id is a known organisation, else matched by LGL ID tag.
  def self.import_blank_id(row, columns, seen_ids)
    return [:organisation, nil] if Lgl::KnownOrganisations.include?(lgl_id(row, columns))

    import_by_lgl_id(row, columns, seen_ids, [:blank_id, nil])
  end

  # A row whose External constituent ID is blank or matches no customer,
  # matched through the customer's LGL ID tag. Returns [outcome, message,
  # matched_by_lgl_id]: :in_review when no customer carries the LGL id but
  # a several-matches LGL Review names it, else not_found.
  def self.import_by_lgl_id(row, columns, seen_ids, not_found)
    lgl_id = lgl_id(row, columns)
    return not_found if lgl_id.nil?

    addresses = Lgl::Reconciler.tagged_addresses(lgl_id)
    return in_review(lgl_id) || not_found if addresses.empty?
    return [:several_lgl_id, several_lgl_id_message(addresses)] if addresses.size > 1

    [apply_row(addresses.first, row, columns, seen_ids), nil, true]
  end

  # The row's LGL Constituent ID when it is a number, else nil.
  def self.lgl_id(row, columns)
    lgl_id = columns[LGL_ID_HEADER] && row[columns[LGL_ID_HEADER]].to_s.strip
    lgl_id if lgl_id.to_s.match?(/\A\d+\z/)
  end

  # [:in_review, message] when the LGL id waits on a several-matches LGL
  # Review merge, else nil.
  def self.in_review(lgl_id)
    addresses = Lgl::ReviewList.several_matches_addresses(lgl_id)
    return nil if addresses.empty?

    ids = Lgl::ReviewList.constituent_id_list(addresses.map(&:id))
    [:in_review, "LGL Review: LGL constituent #{lgl_id} matches customers #{ids}: merge them in Stagemgr, then Re-sync"]
  end

  def self.several_lgl_id_message(addresses)
    "#{LGL_ID_HEADER} is on customers #{addresses.map(&:id).join(', ')}: merge them"
  end

  # Enqueues one link-only LglBackfillLinks match job for +lgl_ids+ (donors'
  # and their spouses') when LGL is enabled; returns how many ids were sent (0
  # when none, or on failure). With none to send, every donor and spouse is
  # placed, so Lgl::UnplacedDonors is emptied.
  def self.send_to_matching(lgl_ids)
    return 0 unless Lgl.enabled?

    if lgl_ids.empty?
      Lgl::UnplacedDonors.clear
      return 0
    end

    Resque.enqueue(LglBackfillLinks, LglBackfillLinks::MATCH_MODE, lgl_ids)
    lgl_ids.size
  rescue StandardError => e
    Rails.logger.error("LglDonorImport: could not send #{lgl_ids.size} LGL ids to matching - #{e.message}")
    0
  end

  def self.apply_row(address, row, columns, seen_ids)
    seen_ids << address.id
    apply_tiers(address, tier(row, columns[LAST_HEADER]), tier(row, columns[CURRENT_HEADER]))
  end

  def self.outcome_with_message(outcome)
    [outcome, ROW_MESSAGES.fetch(outcome)]
  end

  def self.tier(row, header)
    row[header].to_s.strip.presence
  end

  def self.apply_tiers(address, last_tier, current_tier)
    current = TIER_COLUMNS.map { |column| address.public_send(column).presence }
    return :unchanged if current == [last_tier, current_tier]

    address.update!(donor_tier_for_last_fiscal_year: last_tier, donor_tier_for_current_fiscal_year: current_tier)
    last_tier.nil? && current_tier.nil? ? :cleared : :updated
  end

  # Clears both tiers on every customer who has one but was not in the file.
  def self.clear_absent(seen_ids)
    with_tier = Address.where.not(donor_tier_for_last_fiscal_year: nil)
                       .or(Address.where.not(donor_tier_for_current_fiscal_year: nil))
    cleared = 0
    with_tier.in_batches(of: CLEAR_BATCH_SIZE) do |batch|
      absent_ids = batch.pluck(:id).reject { |id| seen_ids.include?(id) }
      next if absent_ids.empty?

      cleared += Address.where(id: absent_ids).update_all(TIER_COLUMNS.index_with { nil })
    end
    cleared
  end

  def self.summary(counts)
    "Donor levels: #{counts[:rows]} rows; updated #{counts[:updated]}, unchanged #{counts[:unchanged]}, " \
      "cleared #{counts[:cleared]}, matched by LGL ID #{counts[:by_lgl_id]}, no id #{counts[:blank_id]}, " \
      "organisations (not synced) #{counts[:organisation]}, errors #{error_count(counts)}; sent #{counts[:sent_to_matching]} to LGL matching; " \
      "#{spouse_summary(counts)}"
  end

  def self.spouse_summary(counts)
    return 'spouse levels not checked: LGL error; absent customers were not cleared' if spouses_not_checked?(counts)

    "spouses given their partner's level: updated #{counts[:spouse_updated]}, " \
      "unchanged #{counts[:spouse_unchanged]}; cleared #{counts[:cleared_absent]} absent customers"
  end

  # True when the spouse pass stopped on an error, so absent customers were
  # not cleared.
  def self.spouses_not_checked?(counts)
    counts[:spouses_not_checked].to_i.positive?
  end

  # Rows with an entry in the result file's Error column: an id that is not a
  # number, a number that matches no customer (nor by LGL id), an LGL id
  # tagged on several customers, an LGL id waiting on an LGL Review merge, or
  # a row that could not be saved.
  def self.error_count(counts)
    counts[:error] + counts[:bad_id] + counts[:unmatched] + counts[:several_lgl_id] + counts[:in_review]
  end

  # The result FileStore listing the rows with an Error entry, or nil when
  # no row had one.
  def self.write_results(filestore, problems)
    fs = problems.create(import_name: filestore.file_name, result_prefix: 'donor_import_results')
    fs&.save!
    fs
  end

  def self.notify_uploader(filestore, counts, result_file)
    if filestore.user.nil?
      Rails.logger.info("LglDonorImport: FileStore #{filestore.id} has no user; no completion email sent")
      return
    end

    unless worth_reporting?(counts)
      Rails.logger.info("LglDonorImport: FileStore #{filestore.id} changed nothing; no completion email sent")
      return
    end

    NotificationMailer.donor_levels_imported(filestore, counts, result_file).deliver_now
  end

  # True when the run did or found anything beyond reading the rows and
  # leaving them unchanged: the completion email is sent only then.
  def self.worth_reporting?(counts)
    REPORTED_COUNTS.any? { |key| counts[key].to_i.positive? } || error_count(counts).positive?
  end
end
