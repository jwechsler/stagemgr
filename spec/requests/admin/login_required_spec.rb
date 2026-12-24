require 'rails_helper'
require Rails.root.join('spec/support/authorization_matrix')

# Every address the router serves from a controller under app/controllers/admin
# asks for a login before anything else. The addresses are read from the
# router, so a new admin route is asked the same questions without a line
# being added here. Each is requested by a visitor who is not logged in, the
# ways a browser, a datatable, an autocomplete or a script would ask:
#
#   a full page             -> the login page, with the expiry message
#   .json, .xml, an XHR,
#   or Accept: JSON         -> a bare 401
#
# Every id in a path is one no record has, so a lookup made ahead of the
# login check would answer differently and fail the example.
RSpec.describe 'Admin login requirement', :authz, type: :request do
  include AuthorizationMatrix::RequestHelpers

  inventory = AuthorizationMatrix::Inventory
  inventory.eager_load
  missing_id = AuthorizationMatrix::MISSING_ID

  requests = inventory.routes.flat_map do |route|
    key = "#{route.defaults[:controller]}##{route.defaults[:action]}"
    next [] if AuthorizationMatrix::ROUTED_WITHOUT_ACTION.include?(key)

    path = route.path.spec.to_s.sub('(.:format)', '').gsub(/[:*]\w+/, missing_id.to_s)
    route.verb.split('|').map { |verb| [key, verb.downcase.to_sym, path] }
  end.uniq

  # Not a full page: each of these is answered with a status alone.
  partial = {
    'as .json' => ->(path) { ["#{path}.json", {}] },
    'as .xml' => ->(path) { ["#{path}.xml", {}] },
    'as an XHR' => ->(path) { [path, { xhr: true }] },
    'accepting JSON' => ->(path) { [path, { headers: { 'Accept' => 'application/json' } }] },
    'as a datatable draw' => lambda { |path|
      ["#{path}.json", { params: { draw: 1, start: 0, length: 1000, search: { value: '' } } }]
    }
  }

  before { allow(Resque).to receive(:enqueue) }

  it 'covers the admin routes' do
    expect(requests.size).to be > 350
    expect(requests.map { |_key, verb, _path| verb }.uniq).to match_array(%i[get post patch put delete])
  end

  requests.group_by(&:first).each do |key, key_requests|
    describe key do
      key_requests.each do |_key, verb, path|
        it "#{verb.upcase} #{path}: a full page goes to the login page" do
          outcome = matrix_request(verb, path)

          expect(outcome.page).to be(true)
          expect(outcome).to be_sent_to_login
          expect(session[:return_to]).to eq(verb == :get ? path : nil)
        end

        it "#{verb.upcase} #{path}: anything else gets a bare 401", :aggregate_failures do
          partial.each do |name, build|
            reset!
            target, options = build.call(path)
            outcome = matrix_request(verb, target, **options)

            expect(outcome.raised).to be_nil, "#{name}: raised #{outcome.raised.inspect}"
            expect(outcome.page).to be(false), "#{name}: was treated as a full page"
            expect(outcome.status).to eq(401), "#{name}: #{outcome}"
            expect(outcome.location).to be_nil, "#{name}: #{outcome}"
            expect(outcome.notified).to be_empty, "#{name}: #{outcome}"
            expect(response.body).to be_empty, "#{name}: answered with a body"
            expect(session[:return_to]).to be_nil, "#{name}: remembered a return address"
          end
        end
      end
    end
  end

  # An address ending in an extension Rails has no type for.
  it 'turns an unknown format away too' do
    outcome = matrix_request(:get, '/admin/theaters.unknownformat')

    expect(outcome.raised).to be_nil
    expect(outcome.notified).to be_empty
    expect(outcome.status).to eq(401)
    expect(response.body).to be_empty
  end
end
