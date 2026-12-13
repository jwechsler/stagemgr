# This file is copied to spec/ when you run 'rails generate rspec:install'
require 'spec_helper'

ENV['RAILS_ENV'] ||= 'test'
require File.expand_path('../config/environment', __dir__)
# Prevent database truncation if the environment is production
abort('The Rails environment is running in production mode!') if Rails.env.production?
require 'rspec/rails'
require 'capybara/rails'
require 'authlogic/test_case'

# Add additional requires below this line. Rails is not loaded until this point!
require Rails.root.join('spec/support/printing_service_mock')
require Rails.root.join('spec/support/membership_card_fixtures')
require Rails.root.join('spec/support/bare_time_to_s_detector')
require Rails.root.join('spec/support/concurrent_db_snapshot')
require Rails.root.join('spec/support/javascript_build')

# Requires supporting ruby files with custom matchers and macros, etc, in
# spec/support/ and its subdirectories. Files matching `spec/**/*_spec.rb` are
# run as spec files by default. This means that files in spec/support that end
# in _spec.rb will both be required and run as specs, causing the specs to be
# run twice. It is recommended that you do not name files matching this glob to
# end with _spec.rb. You can configure this pattern with the --pattern
# option on the command line or in ~/.rspec, .rspec or `.rspec-local`.
#
# The following line is provided for convenience purposes. It has the downside
# of increasing the boot-up time by auto-requiring all files in the support
# directory. Alternatively, in the individual `*_spec.rb` files, manually
# require only the support files necessary.
#
# Dir[Rails.root.join('spec/support/**/*.rb')].each { |f| require f }

# Checks for pending migrations and applies them before tests are run.
# If you are not using ActiveRecord, you can remove this line.
ActiveRecord::Migration.maintain_test_schema!

RSpec.configure do |config|
  # If you're not using ActiveRecord, or you'd prefer not to run each of your
  # examples within a transaction, remove the following line or assign false
  # instead of true.
  config.use_transactional_fixtures = true

  # RSpec Rails can automatically mix in different behaviours to your tests
  # based on their file location, for example enabling you to call `get` and
  # `post` in specs under `spec/controllers`.
  #
  # You can disable this behaviour by removing the line below, and instead
  # explicitly tag your specs with their type, e.g.:
  #
  #     RSpec.describe UsersController, :type => :controller do
  #       # ...
  #     end
  #
  # The different available types are documented in the features, such as in
  # https://relishapp.com/rspec/rspec-rails/docs
  config.infer_spec_type_from_file_location!

  # Filter lines from Rails gems in backtraces.
  config.filter_rails_from_backtrace!
  # arbitrary gems may also be filtered via:
  # config.filter_gems_from_backtrace("gem name")

  config.include Authlogic::TestCase
  config.before(:suite) do
    DatabaseCleaner.strategy = :transaction
    DatabaseCleaner.clean_with(:truncation)
  end

  config.around(:each) do |example|
    # :concurrent_db examples drive several threads, each on its own DB
    # connection, so they cannot share one wrapping transaction. They set
    # use_transactional_tests = false and delete every row they create.
    if example.metadata[:concurrent_db]
      example.run
    else
      DatabaseCleaner.cleaning do
        example.run
      end
    end
  end

  # Draper keeps its view context in RequestStore, which no request clears
  # between examples here. A mailer spec otherwise leaves a mailer view
  # context behind, and a later datatable or decorator calling admin route
  # helpers through it fails depending on example order.
  config.before { Draper::ViewContext.clear! }

  # Specs reassign Rails.configuration.x.tktprint or mutate its hash in place, and a
  # later example then sees their print service. Restore a fresh copy of the boot value.
  boot_tktprint = Marshal.dump(Rails.configuration.x.tktprint)
  config.after do
    Rails.configuration.x.tktprint = Marshal.load(boot_tktprint) # rubocop:disable Security/MarshalLoad
    $TKTPRINT = Rails.configuration.x.tktprint # rubocop:disable Style/GlobalVars
  end

  RSpec::Expectations.configuration.on_potential_false_positives = :nothing

  # See spec/support/bare_time_to_s_detector.rb (remove on Rails 7.1+).
  config.after(:suite) do
    report = BareTimeToSDetector.report
    if report && BareTimeToSDetector.report_only?
      warn report
    elsif report
      raise report
    end
  end
end
