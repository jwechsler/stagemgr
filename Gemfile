source 'https://rubygems.org'
# source 'https://rails-assets.org'

gem 'rails', '~> 7.1.0'
# Pinned through the upgrade (Passenger/Rack 3 and Sinatra 3 in Resque::Server; plan R13).
gem 'rack', '~> 2.2'
# connection_pool 3 takes keyword arguments only; Rails 7.1's RedisCacheStore
# (rack-attack's store) still passes a positional hash and fails to boot.
gem 'connection_pool', '~> 2.5'

gem 'bootsnap'
gem 'jsbundling-rails'
gem 'sprockets-rails'

gem 'redcarpet', '~> 3.6' # Markdown

gem 'simple_form', '~> 5.1'
# gem "databasedotcom"
# gem 'restforce', '~> 2.5.3'
# gem "validation_reflection"
gem 'activemerchant'
gem 'activeresource'
gem 'audited'
# 6.5.0 loads lazily (once Active Record has loaded) and allows Rails < 8.1; 6.6.0 drops Rails < 7.2, so it waits for the Rails 7.2 release.
gem 'authlogic', '~> 6.5.0'
gem 'cancancan', '~> 3.3'
gem 'scrypt'
gem 'stripe'
gem 'stripe_event'
# gem "psych", '3.3.3'
# gem "will_paginate"
# gem 'safe_attributes', :require=> 'safe_attributes/base'  # Used to support legacy rails 2 schema names for TrgExport model
gem 'my_emma', git: 'https://github.com/jwechsler/my_emma.git'
# or develop against "~/dev/my_emma"
# gem "my_emma", :path=>"~/dev/my_emma"
# gem 'terrapin'
# gem "htmldiff"
gem 'i18n'          # i18n exposes for dates and money gem
gem 'monetize'
gem 'money'
gem 'money-rails'
gem 'StreetAddress' # parses street addresses for matching checks
# These stop being default gems in Ruby 3.4. The app requires csv directly;
# activesupport 6.1 requires mutex_m without declaring it.
gem 'csv'
gem 'mutex_m'
# gem "gemcutter"
gem 'ajax-datatables-rails', '> 1.0.0'
gem 'cocoon'
gem 'font-awesome-rails'
gem 'haml'
gem 'jquery-datatables'
gem 'jquery-rails'
gem 'jquery-ui-rails'
gem 'postmark-rails'
gem 'rails-jquery-autocomplete' # :git=>"https://github.com/jwechsler/rails3-jquery-autocomplete.git" #:path=>'/Users/jeremyw/dev/rails3-jquery-autocomplete'
gem 'validates_formatting_of'

gem 'dartsass-sprockets'
# sass-embedded 1.98.0 bumped the bundled Dart runtime's minimum to macOS 14
# (its compiler process dies at launch, aborting assets:precompile), which the
# former macOS 13 production machine could not run. Production is on Linux
# now; lifting the cap is a follow-up in docs/rails-upgrade-plan.md.
gem 'sass-embedded', '>= 1.80', '< 1.98'
# Foundation 6.9 via npm (foundation-sites in package.json)
gem 'autoprefixer-rails'

gem 'draper'
gem 'yajl-ruby', require: 'yajl'
# gem 'jqgrid-rails3', :git=>"https://github.com/davebaldwin/jqgrid-rails3.git"
# gem "name_parse", "~> 0.0.5"
gem 'namae'
gem 'rack-attack', require: 'rack/attack'
gem 'redis', '~> 4.8.0'

gem 'ri_cal', git: 'https://github.com/ctide/ri_cal.git'

# scheduling and crons
gem 'redis-namespace'
gem 'resque', '~> 2.6.0', require: 'resque/server'
gem 'resque-lock-timeout'
gem 'resque-retry' # , :git=>"https://github.com/jwechsler/resque-retry.git"
gem 'resque-scheduler'
gem 'whenever', require: false

gem 'activestorage-validator', '0.4.0' # validates blobs for activestorage
gem 'decent_exposure'
gem 'responders'

gem 'dotenv-rails', groups: %i[development test]
gem 'image_processing'
# gem 'mini_magick'
gem 'ruby-vips'

gem 'whiny_validation'

# reports
gem 'chartkick'

group :development do
  gem 'listen'
  #  gem 'g'
  #  gem 'terminal-notifier'
  #  gem 'mongrel'
  gem 'haml-rails'
  gem 'http_logger'
  gem 'pry'
  gem 'pry-rails'

  gem 'haml_lint', require: false
  gem 'rubocop', require: false
  gem 'rubocop-rails', require: false

  # gem 'ruby_parser'  # for declarative authorization eager loading for resque tasks
end

# was also :cucumber, but I don't know why...
group :test do
  gem 'byebug'
  gem 'capybara'
  gem 'factory_bot_rails'
  gem 'puma'
  gem 'rails-controller-testing'
  # gem 'poltergeist'
  gem 'cucumber-rails', '~> 3.1', require: false
  gem 'database_cleaner-active_record'
  gem 'selenium-webdriver', '~> 4.15' # Latest stable version
  gem 'simplecov'
  gem 'stripe-ruby-mock'
end

group :test do
  gem 'syntax'

  gem 'fakeredis', require: 'fakeredis/rspec'
  gem 'flexmock'
  gem 'mocha', require: false
  gem 'rspec-rails', '~> 7.1'
end

group :production, :test do
  #  gem 'newrelic_rpm'
  gem 'exception_notification', '~> 5.0'
  gem 'mysql2'
end

group :cucumber do
  gem 'launchy'
end

# assets

gem 'tzinfo-data', platforms: %i[mingw mswin x64_mingw jruby ruby]

gem 'ffi', '1.17.0'
gem 'nio4r', '~> 2.5.9'
