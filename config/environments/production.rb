require_relative '../../lib/mailer_url_options'
require_relative '../../lib/exception_recipients'

require 'active_support/core_ext/integer/time'

Rails.application.configure do
  # Settings specified here will take precedence over those in config/application.rb.

  # An admin action that finishes without an authorization check is logged and
  # reported, and its response is left as it is. Unset (every other
  # environment) the check raises. See Admin::ApplicationController.
  config.x.authorization_check_report_only = true

  # Code is not reloaded between requests.
  config.cache_classes = true

  # Eager load code on boot. This eager loads most of Rails and
  # your application in memory, allowing both threaded web servers
  # and those relying on copy on write to perform better.
  # Rake tasks automatically ignore this option for performance.
  config.eager_load = true

  # Full error reports are disabled and caching is turned on.
  config.consider_all_requests_local       = false
  config.action_controller.perform_caching = true

  # Ensures that a master key has been made available in either ENV["RAILS_MASTER_KEY"]
  # or in config/master.key. This key is used to decrypt credentials (and other encrypted files).
  # config.require_master_key = true

  # Disable serving static files from the `/public` folder by default since
  # Apache or NGINX already handles this.
  config.public_file_server.enabled = ENV['RAILS_SERVE_STATIC_FILES'].present?

  # Compress CSS using a preprocessor.
  # config.assets.css_compressor = :sass

  # Do not fallback to assets pipeline if a precompiled asset is missed.
  config.assets.compile = false

  # Enable serving of images, stylesheets, and JavaScripts from an asset server.
  # config.asset_host = 'http://assets.example.com'

  # Specifies the header that your server uses for sending files.
  # config.action_dispatch.x_sendfile_header = 'X-Sendfile' # for Apache
  # config.action_dispatch.x_sendfile_header = 'X-Accel-Redirect' # for NGINX

  # Store uploaded files on the local file system (see config/storage.yml for options).
  config.active_storage.service = :local

  # Mount Action Cable outside main process or domain.
  # config.action_cable.mount_path = nil
  # config.action_cable.url = 'wss://example.com/cable'
  # config.action_cable.allowed_request_origins = [ 'http://example.com', /http:\/\/example.*/ ]

  # Force all access to the app over SSL, use Strict-Transport-Security, and use secure cookies.
  # config.force_ssl = true

  # Include generic and useful information about system operation, but avoid logging too much
  # information to avoid inadvertent exposure of personally identifiable information (PII).
  config.log_level = :info

  # Prepend all log lines with the following tags.
  config.log_tags = [:request_id]

  # Rotate logs when they reach 100 MB, with a history of 10 logs
  config.logger = Logger.new(config.paths['log'].first, 10, 100.megabytes)

  # Use a different cache store in production.
  # config.cache_store = :mem_cache_store

  # Use a real queuing backend for Active Job (and separate queues per environment).
  config.active_job.queue_adapter = :resque
  # config.active_job.queue_name_prefix = "stagemgr_production"

  config.action_mailer.perform_caching = false

  # Ignore bad email addresses and do not raise email delivery errors.
  # Set this to true and configure the email server for immediate delivery to raise delivery errors.
  # config.action_mailer.raise_delivery_errors = false

  # Enable locale fallbacks for I18n (makes lookups for any locale fall back to
  # the I18n.default_locale when a translation cannot be found).
  config.i18n.fallbacks = true

  # Log deprecation notices (one warn-level line each; the callstack goes at
  # debug, below log_level). :notify had no subscriber, so they were dropped.
  config.active_support.deprecation = :log

  # Log disallowed deprecations.
  config.active_support.disallowed_deprecation = :log

  # Tell Active Support which deprecation messages to disallow.
  config.active_support.disallowed_deprecation_warnings = []

  # Use default logging formatter so that PID and timestamp are not suppressed.
  config.log_formatter = Logger::Formatter.new

  # Use a different logger for distributed setups.
  # require "syslog/logger"
  # config.logger = ActiveSupport::TaggedLogging.new(Syslog::Logger.new 'app-name')

  if ENV['RAILS_LOG_TO_STDOUT'].present?
    logger           = ActiveSupport::Logger.new(STDOUT)
    logger.formatter = config.log_formatter
    config.logger    = ActiveSupport::TaggedLogging.new(logger)
  end

  # Do not dump schema after migrations.
  config.active_record.dump_schema_after_migration = false

  # Inserts middleware to perform automatic connection switching.
  # The `database_selector` hash is used to pass options to the DatabaseSelector
  # middleware. The `delay` is used to determine how long to wait after a write
  # to send a subsequent read to the primary.
  #
  # The `database_resolver` class is used by the middleware to determine which
  # database is appropriate to use based on the time delay.
  #
  # The `database_resolver_context` class is used by the middleware to set
  # timestamps for the last write to the primary. The resolver uses the context
  # class timestamps to determine how long to wait before reading from the
  # replica.
  #
  # By default Rails will store a last write timestamp in the session. The
  # DatabaseSelector middleware is designed as such you can define your own
  # strategy for connection switching and pass that into the middleware through
  # these configuration options.
  # config.active_record.database_selector = { delay: 2.seconds }
  # config.active_record.database_resolver = ActiveRecord::Middleware::DatabaseSelector::Resolver
  # config.active_record.database_resolver_context = ActiveRecord::Middleware::DatabaseSelector::Resolver::Session
  # Setup payments

  config.after_initialize do
    PaymentProcessing.after_initialize
    if AppSecrets[:my_emma_account_id]
      MyEmma.set_credentials(AppSecrets[:my_emma_username], AppSecrets[:my_emma_password],
                             AppSecrets[:my_emma_account_id])
    else
      MyEmma.disable
    end
  end

  # Lgl is reloadable; its configuration must be re-applied after each code reload.
  config.to_prepare do
    # littlegreenlight: in config/server.yml (ENV overrides), key from AppSecrets;
    # Lgl.configure_from holds every rule (development stays read-only unless
    # writable_address_ids lists the addresses that may be written).
    Lgl.configure_from(Lgl::Settings.from(Rails.configuration.x.server_config),
                       api_key: AppSecrets[:lgl_api_key], environment: Rails.env)
  end

  # Application configuration loaded from YAML. The loaded objects are kept
  # exactly as parsed (string-keyed Hashes) and assigned to config.x.* so that
  # existing string-key access (e.g. config.x.server_config['host']) keeps
  # working. Legacy $GLOBALS alias these via config/initializers/legacy_globals.rb.
  config_data = YAML.load(File.open(Rails.root.join('config/server.yml').to_s)) || {}
  config.x.server_config = (config_data['all'] || {}).deep_merge(config_data['production'] || {}).with_indifferent_access
  config.x.email_address = config.x.server_config.dig('email', 'addresses')
  config.x.payment_config = config.x.server_config['payment_processing']
  config.x.server_config['ext_site_wrapper'] = config.x.server_config['ext_site_wrapper'] || 'ext_site_wrapper'
  config.x.tktprint = (YAML.load(File.open(Rails.root.join('config/ticket_print.yml').to_s)) || {})['production']
  if config.x.server_config['payment_processing'].nil? ||
     config.x.server_config['payment_processing']['additional_card_types'].blank?
    config.x.additional_card_types = []
  else
    config.x.additional_card_types =
      config.x.server_config['payment_processing']['additional_card_types'].split(',').map(&:strip)
  end

  email_config = config.x.server_config['email'] || {}
  delivery_method = email_config['delivery_method']
  config.action_mailer.delivery_method = delivery_method&.to_sym || :test
  if delivery_method.eql?('postmark')
    # Key this :api_token, not :api_key. Mail::Postmark seeds its settings from
    # ENV['POSTMARK_API_TOKEN'] and merges ours on top, then picks
    # settings[:api_token] || settings[:api_key]. Under :api_key a blank env var
    # won that fallback -- "" is truthy in Ruby -- and every send 401'd.
    # AppSecrets keeps a blank on either side from shadowing a real token; note
    # it also flips the precedence, so a non-blank ENV var now wins over the
    # credential rather than losing to it.
    config.action_mailer.postmark_settings = { api_token: AppSecrets[:postmark_api_token] }
  end

  config.x.rand_clause = Arel.sql('RAND()')
  config.x.app_display_name = config.x.server_config['app_name'] || 'StageMgr'
  config.action_mailer.default_url_options = MailerUrlOptions.for(config.x.server_config)
  Rails.application.routes.default_url_options[:host] = config.x.server_config['host'] || 'localhost'

  # Set up notification for issues
end

# Exception notifications
#
# Recipients come from server.yml (email.addresses.exception_notifications),
# falling back to software_address so an installation that never set the key
# still gets its crash reports somewhere real. With neither configured the
# middleware is left out entirely: EmailNotifier would build a mail with no
# recipients and raise from inside the middleware while it is handling the real
# exception, replacing a useful 500 page with a confusing one.
exception_recipients = ExceptionRecipients.for(Rails.configuration.x.email_address)

if exception_recipients.empty?
  # Rails.logger is still nil while an environment file is evaluated, so the
  # warning waits until the app has initialized.
  Rails.application.config.after_initialize do
    Rails.logger.warn('[ExceptionNotification] no email.addresses.exception_notifications or ' \
                      'software_address in server.yml -- crash reports are disabled.')
  end
else
  Stagemgr::Application.config.middleware.use ExceptionNotification::Rack,
                                              ignore_exceptions: [
                                                'ActionController::InvalidAuthenticityToken',
                                                'ActiveRecord::RecordNotFound',
                                                'ActionController::BadRequest',
                                                'Rack::QueryParser::InvalidParameterError'
                                              ] + ExceptionNotifier.ignored_exceptions,
                                              email: {
                                                email_prefix: '[Stagemgr Exception] ',
                                                sender_address: ExceptionRecipients.sender_address(
                                                  Rails.configuration.x.email_address
                                                ),
                                                exception_recipients: exception_recipients,
                                                delivery_method: :sendmail,
                                                # 'user' first: who it happened to, before what they were
                                                # doing (see app/views/exception_notifier/_user.text.erb).
                                                # 'data' is deliberately absent -- EmailNotifier appends it
                                                # itself whenever exception_notifier.exception_data or the
                                                # :data option is non-empty, so listing it would duplicate
                                                # the section.
                                                sections: %w[user request session environment backtrace]
                                              },
                                              error_grouping: true
end
