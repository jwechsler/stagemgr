require 'rails_helper'
require Rails.root.join('spec/support/authorization_matrix')

# The tag names offered while typing a theater tag come from the theaters the
# user may read: their own for a theater user, every theater for staff.
RSpec.describe 'Theater tag suggestions', :authz, type: :request do
  include RequestLogin
  include AuthorizationMatrix::RequestHelpers

  before(:all) do
    @world = AuthorizationMatrix::World.build
    TheaterTag.create!(theater: @world.theater_a, name: 'matrix-own-tag')
    TheaterTag.create!(theater: @world.theater_b, name: 'matrix-other-tag')
  end

  after(:all) { DatabaseCleaner.clean_with(:deletion) }

  let(:world) { @world }

  def suggestions(persona)
    log_in(world.user(persona))
    raise "could not log in as #{persona}" unless response.redirect?

    get '/admin/theaters/autocomplete_tag', params: { term: 'matrix-' }
    response.parsed_body
  end

  it "offers a theater user their own theaters' tags only" do
    expect(suggestions(:producer_own)).to eq(['matrix-own-tag'])
  end

  it 'offers staff the tags of every theater' do
    expect(suggestions(:box_office)).to contain_exactly('matrix-own-tag', 'matrix-other-tag')
    expect(suggestions(:administrator)).to contain_exactly('matrix-own-tag', 'matrix-other-tag')
  end
end
