require 'rails_helper'

RSpec.describe VenuesController, type: :controller do
  def now_playing_play(venue, festival: nil)
    FactoryBot.create(:production,
                      venue: venue,
                      status: Production::ACTIVE,
                      production_class: Production::PRIMETIME,
                      first_preview_at: Date.current,
                      opening_at: Date.current,
                      press_opening_at: Date.current,
                      closing_at: Date.current + 1.week,
                      festival: festival)
  end

  def next_up_play(venue, festival: nil, open: Date.current + 2.weeks)
    FactoryBot.create(:production,
                      venue: venue,
                      status: Production::ACTIVE,
                      production_class: Production::PRIMETIME,
                      first_preview_at: open,
                      opening_at: open,
                      press_opening_at: open,
                      closing_at: open + 2.weeks,
                      festival: festival)
  end

  describe 'GET #now_playing' do
    let(:venue) { FactoryBot.create(:venue) }
    let(:festival) { FactoryBot.create(:festival) }

    it 'partitions grouped festival members into @festival_blocks instead of thumbs' do
      member = now_playing_play(venue, festival: festival)
      other_member = now_playing_play(venue, festival: festival)

      get :now_playing

      blocks = assigns(:festival_blocks)
      expect(blocks.size).to eq(1)
      expect(blocks.first[:festival]).to eq(festival)
      expect(assigns(:now_playing_productions)).not_to include(member, other_member)
    end

    it 'lets a festival lone remaining show occupy the venue slot as a regular thumb' do
      only_member = now_playing_play(venue, festival: festival)

      get :now_playing

      expect(assigns(:festival_blocks)).to be_empty
      expect(assigns(:now_playing_productions)).to include(only_member)
    end

    it 'shows a lone upcoming festival show as the venue next-up thumb' do
      only_member = next_up_play(venue, festival: festival)

      get :now_playing

      expect(assigns(:festival_blocks)).to be_empty
      expect(assigns(:now_playing_productions)).to include(only_member)
    end

    it 'blocks a festival whose shows are all still upcoming instead of dropping it' do
      soonest = next_up_play(venue, festival: festival)
      next_up_play(venue, festival: festival)

      get :now_playing

      blocks = assigns(:festival_blocks)
      expect(blocks.size).to eq(1)
      expect(blocks.first[:festival]).to eq(festival)
      expect(assigns(:now_playing_productions)).not_to include(soonest)
    end

    it 'exposes featured and full production lists per block' do
      now_playing_play(venue, festival: festival)
      extra = now_playing_play(venue, festival: festival)
      # featured_productions requires an active, non-past performance
      FactoryBot.create(:performance, production: extra, performance_date: Date.current)

      get :now_playing

      block = assigns(:festival_blocks).first
      expect(block[:featured].to_a).to include(extra)
      expect(block[:all].to_a).to include(extra)
    end

    it 'leaves the venue slot empty while a festival holds it, never skipping ahead' do
      now_playing_play(venue, festival: festival)
      next_up_play(venue, festival: festival)
      distant = next_up_play(venue, open: Date.current + 8.weeks)

      get :now_playing

      expect(assigns(:now_playing_productions)).not_to include(distant)
      expect(assigns(:festival_blocks).size).to eq(1)
    end

    it 'builds no festival blocks when no active-festival shows are playing' do
      now_playing_play(venue)

      get :now_playing

      expect(assigns(:festival_blocks)).to be_empty
    end
  end

  describe 'GET #now_playing at a venue away from the home location' do
    let(:home_venue) { FactoryBot.create(:venue) }
    let(:away_venue) { FactoryBot.create(:venue, location: FactoryBot.create(:location)) }
    let(:visiting) { FactoryBot.create(:theater, theater_class: Theater::VISITING) }

    before { home_venue } # the home location exists before the away one

    def play_by(theater, venue)
      now_playing_play(venue).tap { |p| p.update!(theater: theater) }
    end

    it 'lists a Default or Co-production show playing at the away venue' do
      default_show = play_by(FactoryBot.create(:theater, theater_class: Theater::DEFAULT), away_venue)
      copro_show = play_by(FactoryBot.create(:theater, theater_class: Theater::COPRO), away_venue)

      get :now_playing

      expect(assigns(:now_playing_productions)).to include(default_show, copro_show)
    end

    it "does not list a visiting company's show playing at the away venue" do
      visiting_show = play_by(visiting, away_venue)

      get :now_playing

      expect(assigns(:now_playing_productions)).not_to include(visiting_show)
    end

    it "still lists a visiting company's show playing at a home venue" do
      visiting_show = play_by(visiting, home_venue)

      get :now_playing

      expect(assigns(:now_playing_productions)).to include(visiting_show)
    end
  end

  describe 'GET #now_playing rendered Plus block' do
    render_views

    let(:venue) { FactoryBot.create(:venue) }

    def offtime_play(venue, short_description:)
      FactoryBot.create(:production,
                        venue: venue,
                        status: Production::ACTIVE,
                        production_class: Production::OFF_TIME,
                        short_description: short_description,
                        first_preview_at: Date.current,
                        opening_at: Date.current,
                        press_opening_at: Date.current,
                        closing_at: Date.current + 1.week)
    end

    it 'heads the section with a venue-styled Plus header followed by a blank line' do
      offtime_play(venue, short_description: 'A late night cabaret')

      get :now_playing

      expect(response.body).to include('<div class=\'venue\'>Plus</div>')
      expect(response.body).to match(%r{<div class='venue'>Plus</div>\s*<br>})
    end

    it 'lists each off-time show with its short description and no promo image' do
      offtime_play(venue, short_description: 'A late night cabaret')

      get :now_playing

      expect(response.body).to include('A late night cabaret')
      expect(response.body).not_to include('nowplaying_thumb_')
    end

    it 'separates each off-time show from the preceding one with a line break' do
      first = offtime_play(venue, short_description: 'First show blurb')
      second = offtime_play(venue, short_description: 'Second show blurb')

      get :now_playing

      expect(assigns(:offtime_productions)).to include(first, second)
      body = response.body
      plus_block = body[body.index('>Plus<')..]
      # One <br> heads the section, one more separates the two shows.
      expect(plus_block.scan(/<br>\s*<div class='production_name'>/).size).to eq(2)
      expect(plus_block).to match(/First show blurb\s*<br>\s*<div class='production_name'>/)
    end
  end

  describe 'widget caching' do
    let(:venue) { FactoryBot.create(:venue) }
    let(:memory_store) { ActiveSupport::Cache::MemoryStore.new }

    before do
      allow(Rails).to receive(:cache).and_return(memory_store)
      now_playing_play(venue)
    end

    %i[now_playing now_playing_fb now_playing_vertical].each do |action|
      it "serves a repeat #{action} request from cache without gathering productions" do
        get action
        expect(response).to have_http_status(:ok)
        first_body = response.body

        expect_any_instance_of(Venue).not_to receive(:now_playing_or_next_up)
        get action

        expect(response.body).to eq(first_body)
      end
    end

    it 'keys the cache on action, background and date' do
      get :now_playing, params: { background: 'dark' }

      expect(memory_store.exist?(['venues/widget', 'now_playing', 'dark', Date.current.iso8601])).to be(true)
    end
  end
end
