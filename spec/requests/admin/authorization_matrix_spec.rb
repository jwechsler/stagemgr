require 'rails_helper'
require Rails.root.join('spec/support/authorization_matrix')

# What each kind of user gets back from each action under /admin, through a
# real login: one example per row and persona. Rows are in
# spec/support/authorization_matrix/rows, one file per controller; the cast
# is AuthorizationMatrix::World.
#
# The guards at the end compare the rows with the router and the controllers,
# so a new admin route or action shows up here.
RSpec.describe 'Admin authorization matrix', :authz, type: :request do
  include RequestLogin
  include AuthorizationMatrix::RequestHelpers

  matrix = AuthorizationMatrix.load_request_rows
  rows = matrix.request_rows.values
  inventory = AuthorizationMatrix::Inventory
  inventory.eager_load

  # The world is built once for the file: every example runs in a
  # transaction that is rolled back, and building it for each of the
  # examples would take many minutes.
  before(:all) { @world = AuthorizationMatrix::World.build }
  after(:all) { DatabaseCleaner.clean_with(:deletion) }

  let(:world) { @world }

  before { allow(Resque).to receive(:enqueue) }

  def resolve(value)
    value.respond_to?(:call) ? value.call(world) : value
  end

  # Builds the request's records, logs the persona in and makes the request.
  def perform(row, persona, path: row.path)
    target = resolve(path)
    options = row.options.slice(:xhr, :as, :headers).merge(params: resolve(row.options[:params]))
    log_in_as(persona)
    matrix_request(row.verb, target, **options.compact)
  end

  # A login that did not take would make every later answer look like an
  # anonymous visitor's.
  def log_in_as(persona)
    user = world.user(persona)
    return unless user

    log_in(user)
    raise "could not log in as #{persona}" unless response.redirect?
  end

  rows.group_by(&:key).each do |key, key_rows|
    describe key do
      key_rows.each do |row|
        row.cells.each do |persona, expected|
          it "#{[row.variant, persona].compact.join(', ')}: #{expected}" do
            unchanged = row.options[:unchanged]
            before = unchanged&.call(world)

            expect(perform(row, persona)).to have_matrix_outcome(expected)
            expect(unchanged.call(world)).to eq(before) if unchanged && expected != :ok
          end
        end

        next unless row.missing

        row.missing[:personas].each do |persona|
          it "#{[row.variant, persona].compact.join(', ')}: an id no record has gets the same response" do
            answered = perform(row, persona)
            # A new session, so the first answer's flash is not carried into
            # the second.
            reset!
            missing = perform(row, persona, path: row.missing[:path])

            expect(missing.signature).to eq(answered.signature)
            expect(missing.notified).to be_empty
          end
        end
      end
    end
  end

  describe 'routes with no action behind them' do
    AuthorizationMatrix::ROUTED_WITHOUT_ACTION.each do |key|
      AuthorizationMatrix::REQUEST_PERSONAS.each do |persona|
        it "#{key}, #{persona}: no_action" do
          log_in_as(persona)
          outcome = matrix_request(inventory.verb_for(key), inventory.path_for(key, AuthorizationMatrix::MISSING_ID))

          expect(outcome).to be_unrouted_action
        end
      end
    end
  end

  describe 'the rows and the application' do
    routed = inventory.routed_actions
    row_keys = rows.map(&:key).uniq

    it 'have a row for every routed admin action when a second rows directory is loaded' do
      skip 'no second rows directory' unless AuthorizationMatrix.extra_rows?
      covered = row_keys + AuthorizationMatrix::ROUTED_WITHOUT_ACTION

      expect(routed - covered).to be_empty
    end

    it 'expect the login check for a visitor who is not logged in, on every row' do
      other = rows.reject { |row| row.cells[:anonymous] == :login }

      expect(other.map(&:label)).to be_empty
    end

    it 'ask about every persona on every row' do
      incomplete = rows.reject do |row|
        unasserted = matrix.unasserted_cells.fetch([row.key, row.variant], [])
        (AuthorizationMatrix::REQUEST_PERSONAS - row.cells.keys - unasserted).empty?
      end

      expect(incomplete.map(&:label)).to be_empty
    end

    it 'have no row for an action that is not routed' do
      expect(row_keys - routed).to be_empty
      expect(row_keys & AuthorizationMatrix::ROUTED_WITHOUT_ACTION).to be_empty
    end

    it 'agree on the routes with no action behind them' do
      expect(inventory.routed_without_action).to eq(AuthorizationMatrix::ROUTED_WITHOUT_ACTION)
    end

    it 'agree on the public controller methods no route reaches' do
      expect(inventory.defined_without_route).to eq(AuthorizationMatrix::DEFINED_WITHOUT_ROUTE)
    end

    it 'agree on which controllers skip the authorization check' do
      expect(inventory.skip_declarations(/\Askip_authorization_check/))
        .to eq(AuthorizationMatrix::SKIP_AUTHORIZATION_CHECK)
      expect(inventory.skip_declarations(/\Askip_(load_and_)?authorize_resource/))
        .to eq(AuthorizationMatrix::SKIP_RESOURCE_AUTHORIZATION)
    end
  end
end
