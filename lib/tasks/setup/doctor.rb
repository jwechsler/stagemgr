# frozen_string_literal: true

module Setup
  # Pre-flight check for an installed checkout: is the configuration complete
  # enough for this process to serve traffic?
  #
  # Reports rather than fixes. `rake setup:doctor` exits non-zero when anything
  # is broken, which is what makes it usable as a deploy gate (bin/deploy runs
  # it between migrate and precompile, and bin/docker-entrypoint gates a
  # production boot on it) and as the first thing to run when a fresh install
  # misbehaves.
  #
  # Severity depends on the environment: a missing Stripe key is fatal in
  # production and merely worth mentioning in development, where nobody is
  # taking payments yet. Anything that would break *this* environment — an
  # unresolvable layout, an unreachable database — is fatal everywhere.
  #
  # Needs a booted app (the rake task depends on :environment).
  class Doctor
    OK = :ok
    WARN = :warn
    FAIL = :fail

    MARKS = { OK => '  ok  ', WARN => ' warn ', FAIL => ' FAIL ' }.freeze

    # Anything that looks like credentials in a URL's userinfo section.
    DSN_USERINFO = %r{(?<scheme>[a-z][a-z0-9+.-]*://)(?<userinfo>[^/@\s]+)@}i

    # The password the tracked config/ticket_print.yml.example ships with.
    PRINT_SERVICE_PLACEHOLDER = 'CHANGE_ME'
    LOOPBACK_HOSTS = %w[127.0.0.1 [::1]].freeze
    CSV_INSTEAD_OF_PRINTING = 'Print Tickets queues the CSV list of reservations for its venues instead of ' \
                              'printing, and fulfills no order'

    def initialize(out: $stdout)
      @out = out
      @results = []
    end

    # Runs every check, printing as it goes. Ask #healthy? for the verdict.
    def run
      @results.clear
      check_server_yml
      check_site_theme
      check_site_wrapper_layout
      check_credentials_store
      check_secrets
      check_required_secrets
      check_database
      check_redis
      check_myemma_groups
      check_lgl
      check_lgl_donor_levels
      check_membership_card_spec
      check_membership_card_renderer
      check_ticket_printers
      summarize
      self
    end

    def healthy?
      @results.none? { |severity, _| severity == FAIL }
    end

    # Strips the userinfo from a DSN so a password never reaches the terminal or
    # a CI log. redis://user:pw@host/0 -> redis://***@host/0
    def self.redact(dsn)
      dsn.to_s.gsub(DSN_USERINFO) { "#{Regexp.last_match[:scheme]}***@" }
    end

    private

    def server_config
      Rails.configuration.x.server_config || {}
    end

    # Secrets are only load-bearing for the environment that actually serves
    # patrons. Elsewhere they are advisory (plan A4: prod rules under
    # RAILS_ENV=production).
    def secret_severity
      Rails.env.production? ? FAIL : WARN
    end

    def check_server_yml
      path = Rails.root.join('config/server.yml')
      if path.exist?
        record OK, "config/server.yml present (#{server_config.keys.size} keys merged for #{Rails.env})"
      else
        record FAIL, 'config/server.yml is missing — run `bundle exec rake setup:config`'
      end
    end

    def check_site_theme
      slug = server_config['site_theme'].presence
      return record OK, 'site_theme not set — the generic (unthemed) views are in use' if slug.nil?

      views = Rails.root.join('sites', slug, 'views')
      if views.directory?
        record OK, "site theme '#{slug}' found at sites/#{slug}/views"
      else
        record FAIL, "server.yml sets site_theme: #{slug} but sites/#{slug}/views does not exist — " \
                     "run `bundle exec rake setup:site[#{slug}]` or clear the key"
      end
    end

    # The card geometry is generated from config/membership_card_spec.yml.example
    # by setup:config, like the other config/*.yml files; without it no card
    # can render.
    def check_membership_card_spec
      MembershipCards::Spec.load
      record OK, 'config/membership_card_spec.yml present and parses'
    rescue MembershipCards::RenderError, Psych::SyntaxError, KeyError => e
      record WARN, "member ID cards cannot render: #{e.message.lines.first&.strip}"
    end

    # Member ID cards render through libvips' Pango text operation; composite
    # offsets arrived in 8.10 and older builds render nothing useful. The
    # Helvetica probe confirms the font system has a face to fall back to when
    # an offer has no fonts uploaded (Nimbus Sans on Debian/Ubuntu).
    def check_membership_card_renderer
      require 'vips'
      unless Vips.at_least_libvips?(8, 10)
        return record WARN, "libvips #{Vips.version_string} is older than 8.10 — member ID cards need " \
                            'Pango text and composite offsets; upgrade libvips to print cards'
      end

      Vips::Image.text('H', font: "#{MembershipCards::Assets::FALLBACK_LABEL_FONT} 20", dpi: 72)
      record OK, "libvips #{Vips.version_string} renders text; Helvetica fallback resolves through fontconfig"
    rescue LoadError, Vips::Error => e
      record WARN, "member ID cards cannot render: #{e.message.lines.first&.strip} — " \
                   'install libvips with Pango support and a Helvetica-compatible font (fonts-urw-base35)'
    end

    def check_site_wrapper_layout
      layout = server_config['ext_site_wrapper'].presence
      return record WARN, 'server.yml has no ext_site_wrapper — public pages will use the default layout' if layout.nil?

      if ApplicationController.new.lookup_context.exists?(layout, ['layouts'])
        record OK, "public layout '#{layout}' resolves"
      else
        record FAIL, "server.yml sets ext_site_wrapper: #{layout} but no layouts/#{layout} template resolves — " \
                     'every public page will 500 (standalone installs want `standalone`)'
      end
    end

    # Checked before the per-secret inventory because it explains it: with the
    # file present and no key, every single credential reads as missing and the
    # advice "add it to credentials" is maddening — it is already there.
    def check_credentials_store
      return record WARN, 'AppSecrets is not loaded — skipping the credentials check' unless defined?(AppSecrets)

      case AppSecrets.credentials_status
      when :ok
        record OK, "encrypted credentials readable (#{AppSecrets.credentials_file})"
      when :absent
        record OK, 'no encrypted credentials file — secrets come from the environment'
      when :no_key
        record FAIL, "#{AppSecrets.credentials_file} exists but no decryption key " \
                     "(config/credentials/#{Rails.env}.key or RAILS_MASTER_KEY) — " \
                     'every credential reads as missing'
      else
        record WARN, 'credentials store not inspectable in this process'
      end
    end

    # Sources only, never values.
    def check_secrets
      return unless defined?(AppSecrets)

      report = AppSecrets.report.dup
      report.delete(:credentials_status) # reported by #check_credentials_store

      report.each do |name, info|
        if info[:blank_env]
          record WARN, "#{name}: ENV['#{info[:env]}'] is present but BLANK (ignored) — delete the line; " \
                       "resolved from #{info[:source]}"
        else
          record OK, "#{name}: #{info[:source]}"
        end
      end
    end

    def check_required_secrets
      unless defined?(RequiredSecrets)
        return record WARN, 'RequiredSecrets is not loaded — skipping the required-secrets check'
      end

      missing = RequiredSecrets.missing(server_config: server_config)
      if missing.empty?
        record OK, "all secrets required by this configuration are present (#{Rails.env})"
      else
        missing.each { |name| record secret_severity, RequiredSecrets.describe(name) }
      end

      RequiredSecrets.warn_only_missing(server_config: server_config).each do |name|
        record WARN, RequiredSecrets.describe(name)
      end
    end

    def check_database
      name = ActiveRecord::Base.connection_db_config.database
      ActiveRecord::Base.with_connection { |c| c.select_value('SELECT 1') }
      pending = ActiveRecord::Base.connection_pool.migration_context.needs_migration?
      record OK, "database '#{name}' reachable"
      record FAIL, 'there are pending migrations — run `bundle exec rails db:migrate`' if pending
    rescue StandardError => e
      record FAIL, "database not reachable (#{e.class}: #{first_line(e.message)})"
    end

    def check_redis
      Resque.redis.ping
      record OK, "redis reachable at #{self.class.redact(redis_url)}"
    rescue StandardError => e
      record FAIL, "redis at #{self.class.redact(redis_url)} not reachable (#{e.class}: #{first_line(e.message)})"
    end

    # A mailing-list opt-in that silently reaches no group is invisible until a
    # marketing person asks where the new subscribers went, so the group names
    # from server.yml are resolved against the account here.
    #
    # Only ever a WARN: a group that has not been created yet does not stop this
    # install serving patrons. Skipped entirely unless MyEmma is both configured
    # and writable, which keeps `setup:doctor` off the network in development
    # (MyEmma.read_only!) and in the test suite (no credentials, so disabled?).
    def check_myemma_groups
      return record OK, 'MyEmma is not configured — mailing-list opt-ins are not synced' if MyEmma.disabled?
      return record OK, 'MyEmma is read-only in this environment — group names not verified' if MyEmma.read_only?

      MyEmmaGroups::KEYS.each { |key| record(*myemma_group_result(key)) }
    rescue StandardError => e
      record WARN, "MyEmma groups not verified (#{e.class}: #{first_line(e.message)})"
    end

    # Confirms the LGL API key with one cheap read. Like the MyEmma check it is
    # only ever a WARN and stays off the network when LGL is disabled (test,
    # littlegreenlight.sync off, no key) or read-only (development, or an
    # acceptance-testing allowlist).
    def check_lgl
      settings = Lgl.settings
      return record WARN, lgl_unknown_sync_message(settings.sync_value) unless settings.sync_value_recognized?
      return record OK, 'LGL sync is disabled (littlegreenlight.sync)' unless settings.sync_enabled?

      mode = settings.sync_mode
      return record WARN, "littlegreenlight.sync is #{mode} but LGL_API_KEY is missing" if AppSecrets[:lgl_api_key].nil?
      unless Lgl.enabled?
        return record OK, "LGL sync is #{mode} but LGL is not configured in this environment — " \
                          'constituent ids are not synced'
      end
      return record OK, lgl_read_only_message(settings) if Lgl.read_only?

      Lgl.client.ping
      record OK, "LGL sync is #{mode} — LGL API key accepted"
    rescue StandardError => e
      record WARN, "LGL API key not verified (#{e.class}: #{first_line(e.message)})"
    end

    # The nightly donor levels fetch (LglDonorLevelsFetch) needs only the
    # report link, optional Basic auth and a user to own the import. Never
    # fetches the link: the report is slow to build and the token in it must
    # not reach a log.
    def check_lgl_donor_levels
      unless Lgl.settings.donor_levels_enabled?
        return record OK, 'LGL donor levels import is off (littlegreenlight.donor_tier_report_url blank)'
      end

      email = Rails.configuration.x.email_address['supervisor_notifications']
      if AppSecrets[:lgl_user].nil? ^ AppSecrets[:lgl_password].nil?
        record WARN, 'LGL_USER is set without LGL_PASSWORD (or the reverse): Basic auth is sent only when both are present'
      end
      unless email.present? && User.exists?(email: email)
        return record WARN, 'littlegreenlight.donor_tier_report_url is set but no user has the ' \
                            "email.addresses.supervisor_notifications address #{email}; the nightly import needs one"
      end

      record OK, "LGL donor levels import is on — nightly from the saved report, results to #{email}"
    rescue StandardError => e
      record WARN, "LGL donor levels import not checked (#{e.class}: #{first_line(e.message)})"
    end

    # Named printers from config/ticket_print.yml against the handles stored on
    # venues. Only ever a WARN: a handle this environment does not define,
    # or a printer with no service, still prints (or fails) on the default
    # printer. Never prints a service URL, which carries the tktprint password.
    def check_ticket_printers
      printers = TicketPrinters.all
      warnings = malformed_printer_warnings + placeholder_printer_warnings(printers) +
                 undefined_printer_warnings + unconfigured_printer_warnings(printers) +
                 unconfigured_default_warnings + plain_http_printer_warnings(printers)
      warnings.each { |message| record WARN, message }
      record OK, ticket_printers_summary(printers) if warnings.empty?
    rescue StandardError => e
      record WARN, "ticket printers not checked (#{e.class}: #{first_line(e.message)})"
    end

    # A service reached over plain http:// sends the tktprint password and the
    # patron names on every ticket unencrypted. This machine and single-label
    # hosts (a Docker network's service name) are exempt. Printers that share
    # one service are reported once, by the first label. A URL that does not
    # parse is left to the print client to report.
    def plain_http_printer_warnings(printers)
      exposed = ([TicketPrinters.default] + printers).select { |printer| plain_http_off_machine?(printer.service) }
      exposed.uniq(&:service).map do |printer|
        "ticket printer service for #{printer.label} uses http:// — the tktprint password crosses the " \
          'network unencrypted; put HTTPS in front of tktprint and use an https:// service in config/ticket_print.yml'
      end
    end

    def plain_http_off_machine?(service)
      uri = URI.parse(service.to_s)
      host = uri.host.to_s
      uri.scheme == 'http' && host.include?('.') && LOOPBACK_HOSTS.exclude?(host)
    rescue URI::InvalidURIError
      false
    end

    def malformed_printer_warnings
      TicketPrinters.config_problems.map { |problem| "#{problem} — it is ignored" }
    end

    # A service copied from the example file and never given its password.
    # Printers that share one service are reported once, by the first label.
    def placeholder_printer_warnings(printers)
      unset = ([TicketPrinters.default] + printers).select { |p| p.service.to_s.include?(PRINT_SERVICE_PLACEHOLDER) }
      unset.uniq(&:service).map do |printer|
        "ticket printer service for #{printer.label} still contains #{PRINT_SERVICE_PLACEHOLDER} in " \
          'config/ticket_print.yml — set the tktprint user and password'
      end
    end

    def undefined_printer_warnings
      by_handle = Venue.where.not(ticket_printer: nil).order(:name).pluck(:ticket_printer, :name)
                       .group_by(&:first)
      # named resolves the CSV list handle too, so those venues are not reported.
      by_handle.reject { |handle, _| TicketPrinters.named(handle) }.map do |handle, rows|
        "ticket printer '#{handle}' is not defined in config/ticket_print.yml — " \
          "#{'venue'.pluralize(rows.size)} #{rows.map(&:last).join(', ')} will print on the default printer"
      end
    end

    def unconfigured_printer_warnings(printers)
      printers.reject(&:configured?).map do |printer|
        "ticket printer '#{printer.handle}' (#{printer.label}) has no service and there is no default " \
          "service in config/ticket_print.yml — #{CSV_INSTEAD_OF_PRINTING}"
      end
    end

    # Venues on the default printer when it has no service. Working from the
    # reservations CSV is a legitimate setup, so this is a reminder, not an error.
    def unconfigured_default_warnings
      default = TicketPrinters.default
      return [] if default.configured?

      count = TicketPrinters.venues_for(default).count
      return [] if count.zero?

      ["#{count} #{'venue'.pluralize(count)} #{count == 1 ? 'uses' : 'use'} the default ticket printer, which has no service in " \
       "config/ticket_print.yml — #{CSV_INSTEAD_OF_PRINTING}"]
    end

    def ticket_printers_summary(printers)
      default_set = TicketPrinters.default.configured?
      return "no ticket printing service configured (reservations CSV only)#{csv_list_venues_text}" if printers.empty? && !default_set

      default_text = default_set ? 'default service set' : 'no default service'
      "ticket printers: #{printers.size} named, #{default_text}#{csv_list_venues_text}"
    end

    # Venues deliberately set to the CSV list in Admin: a choice, not a fault.
    def csv_list_venues_text
      count = TicketPrinters.venues_for(TicketPrinters.csv_list).count
      return '' if count.zero?

      ", #{count} #{'venue'.pluralize(count)} set to #{TicketPrinters::CSV_LIST_LABEL}"
    end

    def lgl_unknown_sync_message(word)
      "littlegreenlight.sync is '#{word}', which is not enabled, readonly or disabled — LGL sync is disabled"
    end

    def lgl_read_only_message(settings)
      mode = settings.read_only_mode? ? 'readonly' : 'enabled, downgraded to readonly in development,'
      ids = Lgl.writable_address_ids.to_a.sort
      scope = ids.empty? ? 'every address' : "every address except ids #{ids.join(', ')}"
      "LGL sync is #{mode} — writes skipped for #{scope} — key not verified"
    end

    def myemma_group_result(key)
      name = MyEmmaGroups.name_for(key)
      return [OK, "my_emma: #{key} is blank — nobody is added to that group"] if name.nil?
      return [OK, "my_emma: #{key} '#{name}' found"] if MyEmmaGroups.id_for(key)

      [WARN, "my_emma: #{key} '#{name}' does not exist in this Emma account — " \
             'patrons opting in will not be added to it']
    end

    def redis_url
      ENV['REDIS_URL'].presence || 'redis://localhost:6379'
    end

    # Exception messages can carry the whole DSN (and a stack of context);
    # keep one redacted line.
    def first_line(message)
      self.class.redact(message.to_s.lines.first.to_s.strip)
    end

    def record(severity, message)
      @results << [severity, message]
      @out.puts "[#{MARKS.fetch(severity)}] #{message}"
    end

    def summarize
      failures = @results.count { |severity, _| severity == FAIL }
      warnings = @results.count { |severity, _| severity == WARN }
      @out.puts
      @out.puts "setup:doctor: #{@results.size} checks, #{failures} failed, #{warnings} warning(s)."
    end
  end
end
