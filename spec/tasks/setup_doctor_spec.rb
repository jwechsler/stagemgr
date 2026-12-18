require 'rails_helper'
require Rails.root.join('lib/tasks/setup/doctor')

# The individual checks are exercised directly rather than through #run: a full
# run also touches this machine's database and Redis, and the behaviour worth
# pinning down here is the severity each finding is given — that is what decides
# `rake setup:doctor`'s exit status, and therefore whether a deploy proceeds.
RSpec.describe Setup::Doctor do
  subject(:doctor) { described_class.new(out: output) }

  let(:output) { StringIO.new }

  def in_production
    allow(Rails).to receive(:env).and_return(ActiveSupport::StringInquirer.new('production'))
  end

  describe '.redact' do
    it 'removes the userinfo from a DSN' do
      expect(described_class.redact('redis://appuser:s3cret@redis.example:6379/0'))
        .to eq('redis://***@redis.example:6379/0')
    end

    it 'leaves a DSN without credentials alone' do
      expect(described_class.redact('redis://127.0.0.1:6379/0')).to eq('redis://127.0.0.1:6379/0')
    end

    it 'copes with nil and with plain text' do
      expect(described_class.redact(nil)).to eq('')
      expect(described_class.redact('not a url')).to eq('not a url')
    end
  end

  describe 'required secrets' do
    before do
      allow(RequiredSecrets).to receive(:missing).and_return([:stripe_secret_key])
      allow(RequiredSecrets).to receive(:warn_only_missing).and_return([])
    end

    it 'warns outside production — a developer without a Stripe key is fine' do
      doctor.send(:check_required_secrets)

      expect(output.string).to include('warn')
      expect(doctor).to be_healthy
    end

    it 'fails in production, where a missing key means broken checkout' do
      in_production
      doctor.send(:check_required_secrets)

      expect(output.string).to include('FAIL')
      expect(doctor).not_to be_healthy
    end

    it 'reports success when nothing is missing' do
      allow(RequiredSecrets).to receive(:missing).and_return([])
      doctor.send(:check_required_secrets)

      expect(output.string).to include('all secrets required by this configuration are present')
      expect(doctor).to be_healthy
    end
  end

  describe 'credentials store' do
    before { allow(AppSecrets).to receive(:credentials_file).and_return('config/credentials/production.yml.enc') }

    # The failure that makes every other diagnostic lie: the credentials are
    # there, the key is not, and each secret reads as missing.
    it 'fails when the file is present but undecryptable' do
      allow(AppSecrets).to receive(:credentials_status).and_return(:no_key)
      # No stubbing of anything else: the message must build from Rails.env
      # alone (an earlier version called AppSecrets.env_name without its
      # argument and only a stub kept the spec green).
      doctor.send(:check_credentials_store)

      expect(output.string).to include('FAIL', 'no decryption key', "config/credentials/#{Rails.env}.key",
                                       'RAILS_MASTER_KEY')
      expect(doctor).not_to be_healthy
    end

    it 'is happy when the credentials decrypt' do
      allow(AppSecrets).to receive(:credentials_status).and_return(:ok)

      doctor.send(:check_credentials_store)

      expect(output.string).to include('encrypted credentials readable')
      expect(doctor).to be_healthy
    end

    it 'is happy with no credentials file at all — an ENV-only deployment' do
      allow(AppSecrets).to receive(:credentials_status).and_return(:absent)

      doctor.send(:check_credentials_store)

      expect(output.string).to include('secrets come from the environment')
      expect(doctor).to be_healthy
    end
  end

  describe 'the secrets inventory' do
    it 'does not re-report the credentials status entry as if it were a secret' do
      doctor.send(:check_secrets)

      expect(output.string).not_to include('credentials_status')
    end
  end

  describe 'redis' do
    around do |example|
      original = ENV.fetch('REDIS_URL', nil)
      ENV['REDIS_URL'] = 'redis://appuser:s3cret@redis.example:6379/0'
      example.run
      ENV['REDIS_URL'] = original
    end

    it 'never prints the password, on success or on failure' do
      allow(Resque).to receive(:redis).and_raise(Redis::CannotConnectError,
                                                 'Error connecting to redis://appuser:s3cret@redis.example:6379/0')

      doctor.send(:check_redis)

      expect(output.string).to include('redis://***@redis.example:6379/0')
      expect(output.string).not_to include('s3cret')
      expect(doctor).not_to be_healthy
    end
  end

  # check_database rescues StandardError, so an API slip in the check itself
  # (Rails 7.2 moved migration_context from the connection to the pool) reads
  # as "database not reachable" rather than as an error. The healthy example
  # therefore runs against the real test database with nothing stubbed.
  describe 'the database' do
    let(:database_name) { ActiveRecord::Base.connection_db_config.database }

    it 'reports the real, migrated test database as reachable and nothing else' do
      doctor.send(:check_database)

      expect(output.string).to include("[  ok  ] database '#{database_name}' reachable")
      expect(output.string).not_to include('FAIL', 'not reachable', 'NoMethodError')
      expect(doctor).to be_healthy
    end

    it 'fails on pending migrations while still reporting the database reachable' do
      # Only needs_migration? is faked: the pool still builds its real
      # MigrationContext (a new one on every call), so a wrong seam still fails.
      allow(ActiveRecord::Base.connection_pool).to receive(:migration_context).and_wrap_original do |original|
        original.call.tap { |context| allow(context).to receive(:needs_migration?).and_return(true) }
      end

      doctor.send(:check_database)

      expect(output.string).to include("[  ok  ] database '#{database_name}' reachable")
      expect(output.string).to include('[ FAIL ] there are pending migrations — run `bundle exec rails db:migrate`')
      expect(doctor).not_to be_healthy
    end

    it 'fails with the first line of the error when the server cannot be reached' do
      allow(ActiveRecord::Base).to receive(:with_connection)
        .and_raise(ActiveRecord::ConnectionNotEstablished, "Can't connect to MySQL server\nsecond line")

      doctor.send(:check_database)

      expect(output.string).to eq(
        "[ FAIL ] database not reachable (ActiveRecord::ConnectionNotEstablished: Can't connect to MySQL server)\n"
      )
      expect(doctor).not_to be_healthy
    end
  end

  describe 'the public layout' do
    it 'fails when server.yml points at a template that does not resolve' do
      allow(doctor).to receive(:server_config).and_return('ext_site_wrapper' => 'no_such_layout')

      doctor.send(:check_site_wrapper_layout)

      expect(output.string).to include('FAIL', 'every public page will 500', 'standalone')
      expect(doctor).not_to be_healthy
    end
  end

  # Every example here stubs MyEmma: a doctor run must never reach the network
  # from the test suite (the check is skipped for real, because the test
  # environment sets no MyEmma credentials, so MyEmma.disabled? is true).
  describe 'the MyEmma groups' do
    before do
      allow(MyEmma).to receive(:disabled?).and_return(false)
      allow(MyEmma).to receive(:read_only?).and_return(false)
      allow(MyEmmaGroups).to receive(:name_for).and_return('Newsletter')
      allow(MyEmmaGroups).to receive(:id_for).and_return(11)
    end

    it 'reports each configured group that resolves' do
      doctor.send(:check_myemma_groups)

      expect(output.string).to include('newsletter_group', 'coupon_group', "'Newsletter' found")
      expect(doctor).to be_healthy
    end

    it 'warns — never fails — for a group name that is not in the account' do
      allow(MyEmmaGroups).to receive(:id_for).and_return(nil)

      doctor.send(:check_myemma_groups)

      expect(output.string).to include('warn', 'does not exist in this Emma account')
      expect(doctor).to be_healthy
    end

    it 'says so when a group has been switched off with a blank name' do
      allow(MyEmmaGroups).to receive(:name_for).and_return(nil)

      doctor.send(:check_myemma_groups)

      expect(output.string).to include('is blank — nobody is added to that group')
      expect(doctor).to be_healthy
    end

    it 'makes no API call when MyEmma is not configured' do
      allow(MyEmma).to receive(:disabled?).and_return(true)
      expect(MyEmmaGroups).not_to receive(:id_for)

      doctor.send(:check_myemma_groups)

      expect(output.string).to include('MyEmma is not configured')
    end

    it 'makes no API call in a read-only environment such as development' do
      allow(MyEmma).to receive(:read_only?).and_return(true)
      expect(MyEmmaGroups).not_to receive(:id_for)

      doctor.send(:check_myemma_groups)

      expect(output.string).to include('read-only')
    end

    it 'warns rather than blowing up when the API is unreachable' do
      allow(MyEmmaGroups).to receive(:id_for).and_raise(SocketError, 'getaddrinfo: nodename nor servname provided')

      doctor.send(:check_myemma_groups)

      expect(output.string).to include('warn', 'MyEmma groups not verified')
      expect(doctor).to be_healthy
    end
  end

  # Like MyEmma, every example stubs Lgl so the suite never reaches the network.
  describe 'the LGL key' do
    let(:lgl_client) { instance_double(Lgl::Client, ping: {}) }
    let(:sync_on) { Lgl::Settings.from({ 'littlegreenlight' => { 'sync' => 'enabled' } }, env: {}) }

    before do
      allow(Lgl).to receive_messages(enabled?: true, read_only?: false, client: lgl_client, settings: sync_on)
      allow(AppSecrets).to receive(:[]).and_call_original
      allow(AppSecrets).to receive(:[]).with(:lgl_api_key).and_return('key')
    end

    it 'reports sync disabled, without an API call, when littlegreenlight.sync is off' do
      allow(Lgl).to receive_messages(enabled?: false, settings: Lgl::Settings.from({}, env: {}))

      doctor.send(:check_lgl)

      expect(lgl_client).not_to have_received(:ping)
      expect(output.string).to include('LGL sync is disabled (littlegreenlight.sync)')
      expect(doctor).to be_healthy
    end

    it 'warns, without an API call, when littlegreenlight.sync is not one of the three words' do
      allow(Lgl).to receive_messages(enabled?: false,
                                     settings: Lgl::Settings.from({ 'littlegreenlight' => { 'sync' => 'on' } }, env: {}))

      doctor.send(:check_lgl)

      expect(lgl_client).not_to have_received(:ping)
      expect(output.string).to include('warn', "littlegreenlight.sync is 'on'", 'enabled, readonly or disabled')
      expect(doctor).to be_healthy
    end

    it 'warns when sync is enabled but the key is missing' do
      allow(Lgl).to receive(:enabled?).and_return(false)
      allow(AppSecrets).to receive(:[]).with(:lgl_api_key).and_return(nil)

      doctor.send(:check_lgl)

      expect(lgl_client).not_to have_received(:ping)
      expect(output.string).to include('warn', 'littlegreenlight.sync is enabled but LGL_API_KEY is missing')
      expect(doctor).to be_healthy
    end

    it 'makes no API call when LGL is otherwise not configured (the test environment)' do
      allow(Lgl).to receive(:enabled?).and_return(false)

      doctor.send(:check_lgl)

      expect(lgl_client).not_to have_received(:ping)
      expect(output.string).to include('LGL is not configured in this environment')
    end

    it 'makes no API call when enabled is downgraded to read-only in development' do
      allow(Lgl).to receive_messages(read_only?: true, writable_address_ids: Set[])

      doctor.send(:check_lgl)

      expect(lgl_client).not_to have_received(:ping)
      expect(output.string).to include('LGL sync is enabled, downgraded to readonly in development',
                                       'writes skipped for every address')
    end

    it 'names readonly mode and lists the writable ids when an allowlist is set' do
      readonly = Lgl::Settings.from({ 'littlegreenlight' => { 'sync' => 'readonly' } }, env: {})
      allow(Lgl).to receive_messages(read_only?: true, writable_address_ids: Set[42, 7], settings: readonly)

      doctor.send(:check_lgl)

      expect(lgl_client).not_to have_received(:ping)
      expect(output.string).to include('LGL sync is readonly', 'every address except ids 7, 42')
    end

    it 'confirms the key with one request when writable' do
      doctor.send(:check_lgl)

      expect(lgl_client).to have_received(:ping).once
      expect(output.string).to include('LGL sync is enabled — LGL API key accepted')
      expect(doctor).to be_healthy
    end

    it 'warns rather than failing when the key is rejected' do
      allow(lgl_client).to receive(:ping).and_raise(Lgl::Error.new(status: 401, body: 'unauthorized'))

      doctor.send(:check_lgl)

      expect(output.string).to include('warn', 'LGL API key not verified')
      expect(doctor).to be_healthy
    end
  end

  describe 'the LGL donor levels import' do
    let(:supervisor_email) { Rails.configuration.x.email_address['supervisor_notifications'] }
    let(:report_on) do
      Lgl::Settings.from({ 'littlegreenlight' => { 'donor_tier_report_url' => 'https://lgl.example/r.csv' } }, env: {})
    end

    def stub_lgl_login(user, password)
      allow(AppSecrets).to receive(:[]).and_call_original
      allow(AppSecrets).to receive(:[]).with(:lgl_user).and_return(user)
      allow(AppSecrets).to receive(:[]).with(:lgl_password).and_return(password)
    end

    before do
      allow(Lgl).to receive(:settings).and_return(report_on)
      allow(Lgl::DonorLevelsDownload).to receive(:fetch)
      stub_lgl_login(nil, nil)
    end

    it 'reports the import off when the report link is blank' do
      allow(Lgl).to receive(:settings).and_return(Lgl::Settings.from({}, env: {}))

      doctor.send(:check_lgl_donor_levels)

      expect(output.string).to include('ok', 'LGL donor levels import is off (littlegreenlight.donor_tier_report_url blank)')
    end

    it 'reports the import on and names the recipient, without fetching the report' do
      FactoryBot.create(:user, email: supervisor_email)

      doctor.send(:check_lgl_donor_levels)

      expect(output.string).to include("LGL donor levels import is on — nightly from the saved report, results to #{supervisor_email}")
      expect(output.string).not_to include('warn')
      expect(Lgl::DonorLevelsDownload).not_to have_received(:fetch)
    end

    it 'warns when no user has the supervisor notifications email' do
      doctor.send(:check_lgl_donor_levels)

      expect(output.string).to include('warn', "supervisor_notifications address #{supervisor_email}; the nightly import needs one")
      expect(doctor).to be_healthy
    end

    it 'warns when only one of LGL_USER and LGL_PASSWORD is set' do
      FactoryBot.create(:user, email: supervisor_email)
      stub_lgl_login('reports@example.org', nil)

      doctor.send(:check_lgl_donor_levels)

      expect(output.string).to include('warn', 'LGL_USER is set without LGL_PASSWORD (or the reverse)')
      expect(output.string).not_to include('reports@example.org')
    end

    it 'does not warn about the login when both halves are set' do
      FactoryBot.create(:user, email: supervisor_email)
      stub_lgl_login('reports@example.org', 'pw')

      doctor.send(:check_lgl_donor_levels)

      expect(output.string).not_to include('warn')
    end
  end

  describe 'the membership card spec' do
    it 'warns — never fails — when the generated config file is missing' do
      allow(MembershipCards::Spec).to receive(:load).and_call_original
      allow(File).to receive(:exist?).and_call_original
      allow(File).to receive(:exist?).with(MembershipCards::Spec::PATH).and_return(false)

      doctor.send(:check_membership_card_spec)

      expect(output.string).to include('warn', 'membership_card_spec.yml is missing', 'setup:config')
      expect(doctor).to be_healthy
    end

    it 'is happy when the file is present and parses' do
      doctor.send(:check_membership_card_spec)

      expect(output.string).to include('config/membership_card_spec.yml present')
      expect(doctor).to be_healthy
    end
  end

  describe 'the ticket printers' do
    let(:named_printers_config) do
      { 'service' => 'http://user:secret@tktprint_web:3000',
        'printers' => { 'main_box_office' => { 'label' => 'Main Box Office' },
                        'second_counter' => { 'label' => 'Second Counter', 'service' => 'https://c:pw@second.test' } } }
    end

    after do
      expect(output.string).not_to include('secret', 'pw@', 'tktprint.test', 'second.test')
    end

    it 'is happy with named printers whose handles all resolve' do
      Rails.configuration.x.tktprint = named_printers_config
      FactoryBot.create(:venue, name: 'Main Stage', ticket_printer: 'main_box_office')

      doctor.send(:check_ticket_printers)

      expect(output.string).to include('ok', 'ticket printers: 2 named, default service set')
      expect(output.string).not_to include('warn')
      expect(doctor).to be_healthy
    end

    it 'says reservations CSV only when no printing service is configured' do
      Rails.configuration.x.tktprint = {}

      doctor.send(:check_ticket_printers)

      expect(output.string).to include('ok', 'no ticket printing service configured (reservations CSV only)')
      expect(output.string).not_to include('warn')
      expect(doctor).to be_healthy
    end

    let(:second_counter_only) { { 'label' => 'Second Counter', 'service' => 'https://c:pw@second.test' } }

    it 'warns instead, counting the venues, when no service is configured and a venue exists' do
      Rails.configuration.x.tktprint = {}
      FactoryBot.create(:venue, name: 'Main Stage', ticket_printer: nil)
      FactoryBot.create(:venue, name: 'Studio Annex', ticket_printer: 'lobby_kiosk')

      doctor.send(:check_ticket_printers)

      expect(output.string).to include(
        'warn',
        '2 venues use the default ticket printer, which has no service in config/ticket_print.yml — ' \
        'Print Tickets queues the CSV list of reservations for its venues instead of printing, ' \
        'and fulfills no order'
      )
      expect(output.string).not_to include('reservations CSV only')
      expect(doctor).to be_healthy
    end

    it 'says one venue uses the default printer when only one routes to it' do
      Rails.configuration.x.tktprint = { 'printers' => { 'second_counter' => second_counter_only } }
      FactoryBot.create(:venue, name: 'Main Stage', ticket_printer: nil)
      FactoryBot.create(:venue, name: 'Side Hall', ticket_printer: 'second_counter')

      doctor.send(:check_ticket_printers)

      expect(output.string).to include(
        'warn',
        '1 venue uses the default ticket printer, which has no service in config/ticket_print.yml — ' \
        'Print Tickets queues the CSV list of reservations for its venues instead of printing, ' \
        'and fulfills no order'
      )
    end

    it 'does not warn about the default printer when no venue routes to it' do
      Rails.configuration.x.tktprint = { 'printers' => { 'second_counter' => second_counter_only } }
      FactoryBot.create(:venue, name: 'Side Hall', ticket_printer: 'second_counter')

      doctor.send(:check_ticket_printers)

      expect(output.string).not_to include('default ticket printer', 'warn')
      expect(output.string).to include('ok')
    end

    it 'warns, naming the handle and the venues that store it, when a handle is not defined' do
      Rails.configuration.x.tktprint = named_printers_config
      FactoryBot.create(:venue, name: 'Studio Annex', ticket_printer: 'lobby_kiosk')
      FactoryBot.create(:venue, name: 'Main Stage', ticket_printer: 'lobby_kiosk')
      FactoryBot.create(:venue, name: 'Side Hall', ticket_printer: 'main_box_office')

      doctor.send(:check_ticket_printers)

      expect(output.string).to include(
        'warn',
        "ticket printer 'lobby_kiosk' is not defined in config/ticket_print.yml — " \
        'venues Main Stage, Studio Annex will print on the default printer'
      )
      expect(output.string).not_to include('Side Hall', 'ticket printers: 2 named')
      expect(doctor).to be_healthy
    end

    it 'says venue, singular, when one venue stores an undefined handle' do
      Rails.configuration.x.tktprint = named_printers_config
      FactoryBot.create(:venue, name: 'Studio Annex', ticket_printer: 'lobby_kiosk')

      doctor.send(:check_ticket_printers)

      expect(output.string).to include(
        "ticket printer 'lobby_kiosk' is not defined in config/ticket_print.yml — " \
        'venue Studio Annex will print on the default printer'
      )
    end

    it 'warns about a named printer with no service when there is no default service' do
      Rails.configuration.x.tktprint = {
        'printers' => { 'main_box_office' => { 'label' => 'Main Box Office' },
                        'second_counter' => { 'label' => 'Second Counter', 'service' => 'https://c:pw@second.test' } }
      }

      doctor.send(:check_ticket_printers)

      expect(output.string).to include('warn', "ticket printer 'main_box_office' (Main Box Office) has no service",
                                       'service in config/ticket_print.yml — Print Tickets queues the CSV list ' \
                                       'of reservations for its venues instead of printing, and fulfills no order')
      expect(output.string).not_to include('cannot print')
      expect(output.string).not_to include("'second_counter'")
      expect(doctor).to be_healthy
    end

    it 'warns once when a shared service still has the example password' do
      Rails.configuration.x.tktprint = { 'service' => 'http://stagemgr:CHANGE_ME@tktprint_web:3000',
                                         'printers' => { 'main_box_office' => { 'label' => 'Main Box Office' } } }

      doctor.send(:check_ticket_printers)

      expect(output.string.scan('still contains CHANGE_ME').size).to eq(1)
      expect(output.string).to include('warn', 'ticket printer service for Default printer')
      expect(doctor).to be_healthy
    end

    it 'warns about a printers entry that is not a hash' do
      Rails.configuration.x.tktprint = { 'service' => 'http://user:secret@tktprint_web:3000',
                                         'printers' => { 'main_box_office' => 'Main Box Office' } }

      doctor.send(:check_ticket_printers)

      expect(output.string).to include('warn', "printer 'main_box_office' in config/ticket_print.yml is not a hash")
      expect(doctor).to be_healthy
    end

    it 'warns once, by label and never by URL, when a service on another machine uses http://' do
      Rails.configuration.x.tktprint = { 'service' => 'http://user:secret@ticket.remote.test:3000',
                                         'printers' => { 'main_box_office' => { 'label' => 'Main Box Office' } } }

      doctor.send(:check_ticket_printers)

      expect(output.string.scan('uses http://').size).to eq(1)
      expect(output.string).to include('warn', 'ticket printer service for Default printer uses http://',
                                       'use an https:// service in config/ticket_print.yml')
      expect(output.string).not_to include('remote.test')
      expect(doctor).to be_healthy
    end

    it 'names the printer whose own service uses http://' do
      Rails.configuration.x.tktprint = {
        'service' => 'https://user:secret@ticket.remote.test',
        'printers' => { 'second_counter' => { 'label' => 'Second Counter', 'service' => 'http://c:pw@10.0.0.7:3000' } }
      }

      doctor.send(:check_ticket_printers)

      expect(output.string).to include('warn', 'ticket printer service for Second Counter uses http://')
      expect(output.string).not_to include('Default printer uses', '10.0.0.7')
    end

    it 'accepts http:// to this machine or a Docker network name, and https:// anywhere' do
      ['http://u:secret@localhost:3000', 'http://u:secret@127.0.0.1:3000', 'http://u:secret@tktprint_web:3000',
       'https://u:secret@ticket.remote.test'].each do |service|
        Rails.configuration.x.tktprint = { 'service' => service }

        doctor.send(:check_ticket_printers)
      end

      expect(output.string).not_to include('uses http://')
    end

    it 'leaves a service URL that does not parse to the print client' do
      Rails.configuration.x.tktprint = { 'service' => 'http://u:se cret@ticket.remote.test' }

      doctor.send(:check_ticket_printers)

      expect(output.string).not_to include('uses http://', 'not checked', 'se cret')
    end

    it 'does not report a venue set to the CSV list as an undefined printer' do
      Rails.configuration.x.tktprint = named_printers_config
      FactoryBot.create(:venue, name: 'Studio Annex', ticket_printer: 'csv_list')

      doctor.send(:check_ticket_printers)

      expect(output.string).not_to include('warn', "'csv_list' is not defined", 'Studio Annex')
      expect(doctor).to be_healthy
    end

    it 'counts the venues set to the CSV list at the end of the OK summary' do
      Rails.configuration.x.tktprint = named_printers_config
      FactoryBot.create(:venue, name: 'Main Stage', ticket_printer: 'main_box_office')
      FactoryBot.create(:venue, name: 'Studio Annex', ticket_printer: 'csv_list')

      doctor.send(:check_ticket_printers)

      expect(output.string).to include(
        'ok', 'ticket printers: 2 named, default service set, 1 venue set to CSV list (no printing)'
      )
      expect(output.string).not_to include('warn')
    end

    it 'warns that csv_list under printers: is a reserved name' do
      Rails.configuration.x.tktprint = named_printers_config.merge(
        'printers' => named_printers_config['printers'].merge('csv_list' => { 'label' => 'Spreadsheet' })
      )

      doctor.send(:check_ticket_printers)

      expect(output.string).to include('warn', "printer 'csv_list' in config/ticket_print.yml is a reserved name",
                                       'it is ignored')
      expect(doctor).to be_healthy
    end
  end

  describe 'the site theme' do
    it 'fails when server.yml names a theme directory that is not there' do
      allow(doctor).to receive(:server_config).and_return('site_theme' => 'nowhere')

      doctor.send(:check_site_theme)

      expect(output.string).to include('FAIL', 'setup:site[nowhere]')
      expect(doctor).not_to be_healthy
    end

    it 'is happy with no theme — the generic views are a valid configuration' do
      allow(doctor).to receive(:server_config).and_return({})

      doctor.send(:check_site_theme)

      expect(doctor).to be_healthy
    end
  end
end
