# frozen_string_literal: true

module Lgl
  # The LGL ids LGL matching (LglBackfillLinks MATCH_MODE) found to be
  # organisations, remembered in Redis (shared by web and workers) so the
  # nightly donor levels import can leave them out: its file has no
  # is-organisation column. Each id expires after TTL, so a constituent that
  # stops being an organisation is sent to matching again within a month.
  #
  # Redis errors are logged and swallowed: an id is then simply not known, and
  # the import never fails because of it.
  module KnownOrganisations
    TTL = 30.days
    KEY_PREFIX = 'lgl:known_organisation:'
    NUMERIC = /\A\d+\z/

    module_function

    # Remembers +ids+ (LGL ids) for TTL; returns how many were stored.
    def add(ids)
      ids = Array(ids).map { |id| id.to_s.strip }.grep(NUMERIC).uniq
      ids.each { |id| Resque.redis.set(key(id), '1', ex: TTL.to_i) }
      ids.size
    rescue StandardError => e
      log_error('add', e)
      0
    end

    def include?(id)
      id = id.to_s.strip
      return false unless NUMERIC.match?(id)

      Resque.redis.get(key(id)).present?
    rescue StandardError => e
      log_error('lookup', e)
      false
    end

    def key(id)
      "#{KEY_PREFIX}#{id}"
    end

    def log_error(what, error)
      Rails.logger.error("[LGL] known organisations #{what} failed: #{error.class}: #{error.message}")
    end
  end
end
