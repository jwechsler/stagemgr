# frozen_string_literal: true

module Lgl
  # The donors, and donors' spouses, LGL matching (LglBackfillLinks
  # MATCH_MODE) could not give a Stagemgr customer, stored in Redis (shared by
  # web and workers) as one JSON list with no expiry, for the LGL Sync page.
  # Each real matching run replaces the list; a donor levels import with
  # nothing to send to matching clears it.
  #
  # Redis errors are logged and swallowed: the list then reads as empty, and
  # neither the job nor the page fails because of it.
  module UnplacedDonors
    KEY = 'lgl:unplaced_donors'
    # Lgl::Reconciler#apply outcomes that leave a donor without a customer.
    # :review shows in LGL Review and :org_skipped is deliberate.
    OUTCOMES = %i[no_contact no_name invalid_email not_created].freeze
    REASONS = {
      no_contact: 'No email or street address in LGL',
      no_name: 'No name in LGL',
      invalid_email: 'The email address in LGL is not valid',
      # Link-only matching found no customer: either LGL has no email (only a
      # street address) or no customer has its email and last name.
      not_created: 'No email in LGL that a customer with the same last name has'
    }.freeze

    Entry = Data.define(:lgl_id, :name, :outcome, :recorded_at) do
      def reason
        REASONS.fetch(outcome, outcome.to_s.humanize)
      end
    end

    module_function

    def unplaced?(outcome)
      OUTCOMES.include?(outcome&.to_sym)
    end

    # Replaces the stored list with +entries+ (hashes or Entry objects with
    # lgl_id, name, outcome and recorded_at); returns how many were stored.
    def replace(entries)
      rows = Array(entries).map { |entry| serialise(entry) }
      Resque.redis.set(KEY, rows.to_json)
      rows.size
    rescue StandardError => e
      log_error('replace', e)
      0
    end

    def clear
      Resque.redis.del(KEY)
    rescue StandardError => e
      log_error('clear', e)
      nil
    end

    # Entry objects sorted by name, then LGL id; [] on a Redis error.
    def all
      json = Resque.redis.get(KEY)
      return [] if json.blank?

      JSON.parse(json).map { |row| deserialise(row) }.sort_by { |entry| [entry.name.downcase, entry.lgl_id.to_i] }
    rescue StandardError => e
      log_error('read', e)
      []
    end

    def serialise(entry)
      entry = entry.to_h.symbolize_keys
      { 'lgl_id' => entry[:lgl_id].to_s, 'name' => entry[:name].to_s, 'outcome' => entry[:outcome].to_s,
        'recorded_at' => entry[:recorded_at]&.iso8601 }
    end

    def deserialise(row)
      Entry.new(lgl_id: row['lgl_id'].to_s, name: row['name'].to_s, outcome: row['outcome'].to_s.to_sym,
                recorded_at: row['recorded_at'].presence && Time.zone.parse(row['recorded_at']))
    end

    def log_error(what, error)
      Rails.logger.error("[LGL] unplaced donors #{what} failed: #{error.class}: #{error.message}")
    end
  end
end
