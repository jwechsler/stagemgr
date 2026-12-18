require 'rails_helper'

RSpec.describe Venue, type: :model do
  let(:venue) { FactoryBot.create(:venue) }

  def play(**attrs)
    FactoryBot.create(:production, {
      venue: venue,
      status: Production::ACTIVE,
      production_class: Production::PRIMETIME
    }.merge(attrs))
  end

  def dated(start, closing)
    { first_preview_at: start, press_opening_at: start, opening_at: start, closing_at: closing }
  end

  # Visible productions validate their dates, so a dateless one is legacy data.
  def undated_play
    play(**dated(Date.current, Date.current)).tap do |p|
      p.update_columns(first_preview_at: nil, press_opening_at: nil, opening_at: nil, closing_at: nil)
    end
  end

  # The pre-narrowing implementation: filter every production in Ruby.
  def old_now_playing(production_class, through = nil)
    venue.productions.to_a.select do |p|
      p.now_playing?(through) && p.visible? && p.production_class == production_class
    end
  end

  def old_next_up(production_class)
    venue.productions.to_a.select do |p|
      p.first_playing_date > Date.current && p.visible? && p.production_class == production_class
    end
  end

  def production_rows_loaded(&block)
    rows = 0
    callback = lambda do |*, payload|
      rows += payload[:record_count] if payload[:class_name] == 'Production'
    end
    ActiveSupport::Notifications.subscribed(callback, 'instantiation.active_record', &block)
    rows
  end

  describe 'location' do
    it 'is required' do
      unplaced = FactoryBot.build(:venue, location: nil)

      expect(unplaced).not_to be_valid
      expect(unplaced.errors[:location]).to be_present
    end

    it 'defaults to the home location in the factory' do
      expect(venue.location).to eq(Location.home)
    end
  end

  describe 'ticket printer' do
    it 'saves a blank ticket printer as nil' do
      venue = FactoryBot.create(:venue, ticket_printer: '')

      expect(venue.reload.ticket_printer).to be_nil
    end

    it 'saves a whitespace-only ticket printer as nil' do
      venue = FactoryBot.create(:venue, ticket_printer: "  \t ")

      expect(venue.reload.ticket_printer).to be_nil
    end

    it 'keeps a ticket printer handle stripped of surrounding whitespace' do
      venue = FactoryBot.create(:venue, ticket_printer: ' second_counter ')

      expect(venue.reload.ticket_printer).to eq('second_counter')
    end

    it 'accepts and saves a ticket printer handle the config does not define' do
      Rails.configuration.x.tktprint = { 'service' => 'http://tktprint.test:3000', 'printers' => {} }
      venue = FactoryBot.build(:venue, ticket_printer: 'not_in_this_config')

      expect(venue).to be_valid
      venue.save!
      expect(venue.reload.ticket_printer).to eq('not_in_this_config')
    end

    it 'does not inherit a printer from its location' do
      venue = FactoryBot.create(:venue, ticket_printer: nil)

      expect(venue.location).not_to respond_to(:ticket_printer)
      expect(venue.reload.ticket_printer).to be_nil
    end
  end

  describe 'when visit blocks name the venue' do
    let(:sibling) { FactoryBot.create(:venue, location: venue.location) }
    let(:annex) { FactoryBot.create(:location) }
    let!(:block) { FactoryBot.create(:visit_block, location: venue.location, title: 'Stage elevator', venues: [venue]) }

    it 'refuses to destroy a venue a block is limited to and names the block' do
      expect(venue.destroy).to be false
      expect(Venue.exists?(venue.id)).to be true
      expect(block.reload.venues).to include(venue)
      expect(venue.errors.full_messages.to_sentence).to include('Stage elevator')
    end

    it 'refuses to move a venue a block is limited to to another location' do
      venue.location = annex

      expect(venue).not_to be_valid
      expect(venue.errors[:location].join).to include('Stage elevator')
    end

    it 'destroys a venue no block is limited to, even with a block for all venues at the location' do
      FactoryBot.create(:visit_block, location: sibling.location, title: 'Parking')

      expect(sibling.destroy).to be_truthy
      expect(Venue.exists?(sibling.id)).to be false
    end

    it 'moves a venue no block is limited to, even with a block for all venues at the location' do
      FactoryBot.create(:visit_block, location: sibling.location, title: 'Parking')

      expect(sibling.update(location: annex)).to be true
      expect(sibling.reload.location).to eq(annex)
    end
  end

  describe 'scanner devices' do
    it "clears its scanner devices' venue when destroyed, so they admit every venue" do
      studio = FactoryBot.create(:venue, name: 'Studio One')
      expect(studio.visit_blocks).to be_empty
      lobby = FactoryBot.create(:scanner_device, name: 'Lobby phone', venue: studio)
      other = FactoryBot.create(:scanner_device, name: 'Other phone', venue: venue)

      expect(studio.destroy).to be_truthy

      expect(Venue.exists?(studio.id)).to be false
      expect(lobby.reload.venue_id).to be_nil
      expect(other.reload.venue_id).to eq(venue.id)
    end
  end

  describe '#offers_digital_tickets?' do
    let(:sibling) { FactoryBot.create(:venue, location: venue.location) }

    it 'is false when the location has no digital ticket block' do
      FactoryBot.create(:visit_block, location: venue.location)

      expect(venue.offers_digital_tickets?).to be false
    end

    it 'is false when only a non-digital ticket block applies to the venue' do
      FactoryBot.create(:visit_block, :non_digital_ticket, location: venue.location)

      expect(venue.offers_digital_tickets?).to be false
    end

    it 'is true when a digital ticket block applies to every venue at the location' do
      FactoryBot.create(:visit_block, :digital_ticket, location: venue.location)

      expect(venue.offers_digital_tickets?).to be true
      expect(sibling.offers_digital_tickets?).to be true
    end

    it 'is true only for the venue a digital ticket block is limited to' do
      FactoryBot.create(:visit_block, :digital_ticket, location: venue.location, venues: [venue])

      expect(venue.offers_digital_tickets?).to be true
      expect(sibling.offers_digital_tickets?).to be false
    end
  end

  describe '#external?' do
    it 'is false for a venue at the home location' do
      home = FactoryBot.create(:location, home: true)

      expect(FactoryBot.create(:venue, location: home)).not_to be_external
    end

    it 'is true for a venue at any other location' do
      FactoryBot.create(:location, home: true)
      away = FactoryBot.create(:location)

      expect(FactoryBot.create(:venue, location: away)).to be_external
    end
  end

  context 'with current, closed, hidden, future, undated and off-time productions' do
    let!(:current) { play(**dated(Date.current - 1.week, Date.current + 1.week)) }
    let!(:closed) { play(**dated(Date.current - 2.months, Date.current - 1.month)) }
    let!(:hidden) { play(status: Production::INACTIVE, **dated(Date.current - 1.week, Date.current + 1.week)) }
    let!(:future) { play(**dated(Date.current + 1.month, Date.current + 2.months)) }
    let!(:undated) { undated_play }
    let!(:off_time) do
      play(production_class: Production::OFF_TIME, **dated(Date.current - 1.week, Date.current + 1.week))
    end

    it 'returns exactly what filtering every production in Ruby returns' do
      expect(venue.now_playing(Production::PRIMETIME)).to contain_exactly(*old_now_playing(Production::PRIMETIME))
      expect(venue.now_playing(Production::PRIMETIME)).to contain_exactly(current)
      expect(venue.now_playing(Production::OFF_TIME)).to contain_exactly(off_time)
    end

    it 'honours a wider through date the same way as the Ruby filter' do
      through = Date.current + 6.weeks
      expect(venue.now_playing(Production::PRIMETIME, through))
        .to contain_exactly(*old_now_playing(Production::PRIMETIME, through))
    end

    it 'does not load closed or hidden productions' do
      venue.reload
      rows = production_rows_loaded { venue.now_playing(Production::PRIMETIME) }
      # current, future and undated are not closed, visible and primetime
      expect(rows).to eq(3)
      expect(rows).to be < venue.productions.count
    end
  end

  context 'with nothing current' do
    let!(:closed) { play(**dated(Date.current - 2.months, Date.current - 1.month)) }
    let!(:hidden) { play(status: Production::INACTIVE, **dated(Date.current + 1.week, Date.current + 3.weeks)) }
    let!(:later) { play(**dated(Date.current + 2.months, Date.current + 3.months)) }
    let!(:soonest) { play(**dated(Date.current + 1.month, Date.current + 2.months)) }
    let!(:off_time) do
      play(production_class: Production::OFF_TIME, **dated(Date.current + 1.week, Date.current + 2.weeks))
    end

    it 'returns the soonest future production, as the Ruby filter would' do
      expected = old_next_up(Production::PRIMETIME).min_by(&:first_preview_at)
      expect(venue.now_playing_or_next_up(Production::PRIMETIME)).to eq([expected])
      expect(expected).to eq(soonest)
    end

    it 'keeps a production with no dates as a next-up candidate' do
      [later, soonest].each(&:destroy)
      undated = undated_play
      expect(old_next_up(Production::PRIMETIME)).to eq([undated])
      expect(venue.reload.now_playing_or_next_up(Production::PRIMETIME)).to eq([undated])
    end

    it 'does not load closed or hidden productions for the next-up set' do
      venue.reload
      rows = production_rows_loaded { venue.now_playing_or_next_up(Production::PRIMETIME) }
      # now_playing loads later and soonest (not closed); next-up loads them again
      expect(rows).to eq(4)
    end
  end

  describe '#producing_now_playing' do
    let(:venue) do
      FactoryBot.create(:location, home: true) unless Location.home
      FactoryBot.create(:venue, location: FactoryBot.create(:location))
    end
    let(:default_theater) { FactoryBot.create(:theater, theater_class: Theater::DEFAULT) }
    let(:copro_theater) { FactoryBot.create(:theater, theater_class: Theater::COPRO) }
    let(:visiting_theater) { FactoryBot.create(:theater, theater_class: Theater::VISITING) }
    let(:playing_now) { dated(Date.current - 1.week, Date.current + 1.week) }

    it 'is asked of a venue away from the home location' do
      expect(venue).to be_external
    end

    it 'returns a Default theater production playing now' do
      show = play(theater: default_theater, **playing_now)

      expect(venue.producing_now_playing(Production::PRIMETIME)).to contain_exactly(show)
    end

    it 'returns a Co-production theater production playing now' do
      show = play(theater: copro_theater, **playing_now)

      expect(venue.producing_now_playing(Production::PRIMETIME)).to contain_exactly(show)
    end

    it "excludes a visiting company's production playing now" do
      play(theater: visiting_theater, **playing_now)

      expect(venue.producing_now_playing(Production::PRIMETIME)).to be_empty
    end

    it "returns a producing theater's production that opens within two weeks" do
      show = play(theater: default_theater, **dated(Date.current + 5.days, Date.current + 5.weeks))

      expect(venue.producing_now_playing(Production::PRIMETIME)).to contain_exactly(show)
    end

    it "excludes a producing theater's production that opens more than two weeks out" do
      play(theater: default_theater, **dated(Date.current + 30.days, Date.current + 8.weeks))

      expect(venue.producing_now_playing(Production::PRIMETIME)).to be_empty
    end

    it 'excludes a production of another production class' do
      play(theater: default_theater, production_class: Production::OFF_TIME, **playing_now)

      expect(venue.producing_now_playing(Production::PRIMETIME)).to be_empty
    end
  end
end
