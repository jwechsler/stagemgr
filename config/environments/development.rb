require_relative '../../lib/mailer_url_options'

require 'active_support/core_ext/integer/time'

Rails.application.configure do
  # Settings specified here will take precedence over those in config/application.rb.

  # In the development environment your application's code is reloaded any time
  # it changes. This slows down response time but is perfect for development
  # since you don't have to restart the web server when you make code changes.
  config.cache_classes = false

  # Do not eager load code on boot.
  config.eager_load = false

  # Show full error reports.
  config.consider_all_requests_local = true

  # Enable server timing
  config.server_timing = true

  # Enable/disable caching. By default caching is disabled.
  # Run rails dev:cache to toggle caching.
  if Rails.root.join('tmp/caching-dev.txt').exist?
    config.action_controller.perform_caching = true
    config.action_controller.enable_fragment_cache_logging = true

    config.cache_store = :memory_store
    config.public_file_server.headers = {
      'Cache-Control' => "public, max-age=#{2.days.to_i}"
    }
  else
    config.action_controller.perform_caching = false

    config.cache_store = :null_store
  end

  # Store uploaded files on the local file system (see config/storage.yml for options).
  config.active_storage.service = :local

  # Surface delivery failures in development. With this off, a hard 401 from
  # Postmark was swallowed and still logged as "Delivered mail", so broken
  # credentials looked like successful sends.
  config.action_mailer.raise_delivery_errors = true

  config.action_mailer.perform_caching = false

  # Print deprecation notices to the Rails logger.
  config.active_support.deprecation = :log

  # Use a real queuing backend for Active Job (and separate queues per environment).
  config.active_job.queue_adapter = :inline

  # Raise exceptions for disallowed deprecations.
  config.active_support.disallowed_deprecation = :raise

  # Tell Active Support which deprecation messages to disallow.
  config.active_support.disallowed_deprecation_warnings = []

  # Raise an error on page load if there are pending migrations.
  config.active_record.migration_error = :page_load

  # Highlight code that triggered database queries in logs.
  config.active_record.verbose_query_logs = true

  # Debug mode disables concatenation and preprocessing of assets.
  # This option may cause significant delays in view rendering with a large
  # number of complex assets.
  config.assets.debug = true

  # Suppress logger output for asset requests.
  config.assets.quiet = true

  # Raises error for missing translations.
  # config.i18n.raise_on_missing_translations = true

  # Annotate rendered view with file names.
  # config.action_view.annotate_rendered_view_with_filenames = true

  # Use an evented file watcher to asynchronously detect changes in source code,
  # routes, locales, etc. This feature depends on the listen gem.
  config.file_watcher = ActiveSupport::EventedFileUpdateChecker

  # Uncomment if you wish to allow Action Cable access from any origin.
  # config.action_cable.disable_request_forgery_protection = true

  # Setup paypal module

  config.after_initialize do
    ActiveMerchant::Billing::Base.mode = :test
    PaymentProcessing.after_initialize
    if AppSecrets[:my_emma_account_id]
      MyEmma.set_credentials(AppSecrets[:my_emma_username], AppSecrets[:my_emma_password],
                             AppSecrets[:my_emma_account_id])
    end
    # Development must never write to the live Emma account: reads work with
    # the credentials above, writes are skipped (and logged) regardless.
    MyEmma.read_only!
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
  config.x.tktprint = (YAML.load(File.open(Rails.root.join('config/ticket_print.yml').to_s)) || {})['development']
  config_data = YAML.load(File.open(Rails.root.join('config/server.yml').to_s)) || {}
  config.x.server_config = (config_data['all'] || {}).deep_merge(config_data['development'] || {}).with_indifferent_access
  config.x.payment_config = config.x.server_config['payment_processing']
  config.x.server_config['ext_site_wrapper'] = config.x.server_config['ext_site_wrapper'] || 'ext_site_wrapper'
  config.x.email_address = config.x.server_config.dig('email', 'addresses')
  config.action_mailer.default_url_options = MailerUrlOptions.for(config.x.server_config)
  config.x.rand_clause = Arel.sql('RAND()')

  email_config = config.x.server_config['email'] || {}
  delivery_method = email_config['delivery_method']
  config.action_mailer.delivery_method = delivery_method&.to_sym || :test
  if delivery_method.eql?('postmark')
    # Key this :api_token, not :api_key. Mail::Postmark seeds its settings from
    # ENV['POSTMARK_API_TOKEN'] and merges ours on top, then picks
    # settings[:api_token] || settings[:api_key]. Under :api_key a blank env var
    # won that fallback -- "" is truthy in Ruby -- and every send 401'd.
    # AppSecrets keeps a blank on either side from shadowing a real token.
    config.action_mailer.postmark_settings = { api_token: AppSecrets[:postmark_api_token] }
  end

  if config.x.server_config['payment_processing'].nil? ||
     config.x.server_config['payment_processing']['additional_card_types'].blank?
    config.x.additional_card_types = []
  else
    config.x.additional_card_types =
      config.x.server_config['payment_processing']['additional_card_types'].split(',').map(&:strip)
  end
  config.x.app_display_name = config.x.server_config['app_name'] || 'StageMgr'
  Rails.application.routes.default_url_options[:host] = config.x.server_config['host'] || 'localhost'

  # Allow binding from ngrok.io for remote testing
  config.hosts << 'jw-macbook-m4'
  config.hosts << /.*\.ngrok\.io/
  config.hosts << /.*\.ngrok\.app/
end
