require 'rails_helper'

RSpec.describe VisitInformation do
  let(:location) { FactoryBot.create(:location, pickup_point: 'front desk') }
  let(:venue) { FactoryBot.create(:venue, location: location) }
  let(:other_venue) { FactoryBot.create(:venue, location: location) }

  def order_at(venue)
    production = Production.new(venue: venue)
    Order.new(performance: Performance.new(production: production))
  end

  describe '.for' do
    it 'reads the venue of the order performance production' do
      expect(described_class.for(order_at(venue)).venue).to eq(venue)
    end
  end

  describe '#blocks' do
    it 'returns the active blocks for the venue in position order' do
      first = FactoryBot.create(:visit_block, location: location, title: 'First')
      second = FactoryBot.create(:visit_block, location: location, title: 'Second')
      third = FactoryBot.create(:visit_block, location: location, title: 'Third')
      third.move_up!
      third.move_up!

      expect(described_class.new(venue).blocks).to eq([third, first, second])
    end

    it 'excludes blocks limited to another venue at the same location' do
      everywhere = FactoryBot.create(:visit_block, location: location)
      FactoryBot.create(:visit_block, location: location, venue_scope: VisitBlock::SOME_VENUES,
                                      venues: [other_venue])

      expect(described_class.new(venue).blocks).to eq([everywhere])
    end

    it 'includes blocks limited to the venue itself' do
      mine = FactoryBot.create(:visit_block, location: location, venue_scope: VisitBlock::SOME_VENUES,
                                             venues: [venue])

      expect(described_class.new(venue).blocks).to eq([mine])
    end

    it 'excludes blocks of another location' do
      FactoryBot.create(:visit_block, location: FactoryBot.create(:location))

      expect(described_class.new(venue).blocks).to be_empty
    end

    it 'is empty without a venue' do
      expect(described_class.new(nil).blocks).to eq([])
    end

    it 'leaves out the digital ticket block and keeps the others in order' do
      first = FactoryBot.create(:visit_block, location: location, title: 'First')
      FactoryBot.create(:visit_block, :digital_ticket, location: location)
      last = FactoryBot.create(:visit_block, location: location, title: 'Last')

      expect(described_class.new(venue).blocks).to eq([first, last])
    end

    it 'leaves out the non-digital ticket block and keeps the others in order' do
      first = FactoryBot.create(:visit_block, location: location, title: 'First')
      FactoryBot.create(:visit_block, :non_digital_ticket, location: location)
      last = FactoryBot.create(:visit_block, location: location, title: 'Last')

      expect(described_class.new(venue).blocks).to eq([first, last])
    end
  end

  describe '#non_digital_ticket_block' do
    it 'returns the non-digital ticket block that applies to the venue' do
      FactoryBot.create(:visit_block, location: location)
      pickup = FactoryBot.create(:visit_block, :non_digital_ticket, location: location)

      expect(described_class.new(venue).non_digital_ticket_block).to eq(pickup)
    end

    it 'is nil when the only non-digital block is limited to another venue' do
      FactoryBot.create(:visit_block, :non_digital_ticket, location: location, venues: [other_venue])

      expect(described_class.new(venue).non_digital_ticket_block).to be_nil
    end

    it 'is nil when the location has no non-digital block' do
      FactoryBot.create(:visit_block, location: location)
      FactoryBot.create(:visit_block, :digital_ticket, location: location)

      expect(described_class.new(venue).non_digital_ticket_block).to be_nil
    end

    it 'is nil without a venue' do
      expect(described_class.new(nil).non_digital_ticket_block).to be_nil
    end

    it 'keeps the digital and non-digital blocks apart when both apply' do
      pickup = FactoryBot.create(:visit_block, :non_digital_ticket, location: location)
      digital = FactoryBot.create(:visit_block, :digital_ticket, location: location)
      information = described_class.new(venue)

      expect(information.digital_ticket_block).to eq(digital)
      expect(information.non_digital_ticket_block).to eq(pickup)
      expect(information.blocks).to be_empty
    end
  end

  describe '#digital_ticket_block' do
    it 'returns the digital ticket block that applies to the venue' do
      FactoryBot.create(:visit_block, location: location)
      digital = FactoryBot.create(:visit_block, :digital_ticket, location: location)

      expect(described_class.new(venue).digital_ticket_block).to eq(digital)
    end

    it 'is nil when the only digital block is limited to another venue' do
      FactoryBot.create(:visit_block, :digital_ticket, location: location, venues: [other_venue])

      expect(described_class.new(venue).digital_ticket_block).to be_nil
    end

    it 'is nil when the location has no digital block' do
      FactoryBot.create(:visit_block, location: location)

      expect(described_class.new(venue).digital_ticket_block).to be_nil
    end

    it 'is nil without a venue' do
      expect(described_class.new(nil).digital_ticket_block).to be_nil
    end

    it 'shares one visit block query with #blocks' do
      FactoryBot.create(:visit_block, location: location)
      FactoryBot.create(:visit_block, :digital_ticket, location: location)
      information = described_class.new(venue.reload)
      queries = []
      callback = ->(*, payload) { queries << payload[:sql] if payload[:sql].include?('visit_blocks') }

      ActiveSupport::Notifications.subscribed(callback, 'sql.active_record') do
        information.blocks
        information.digital_ticket_block
        information.any?
      end

      expect(queries.size).to eq(1)
    end
  end

  describe '#any?' do
    it 'is true when the venue has a block' do
      FactoryBot.create(:visit_block, location: location)

      expect(described_class.new(venue).any?).to be(true)
    end

    it 'is false when the only block is the digital ticket block' do
      FactoryBot.create(:visit_block, :digital_ticket, location: location)

      expect(described_class.new(venue).any?).to be(false)
    end

    it 'is false when the only blocks are the ticket delivery blocks' do
      FactoryBot.create(:visit_block, :digital_ticket, location: location)
      FactoryBot.create(:visit_block, :non_digital_ticket, location: location)

      expect(described_class.new(venue).any?).to be(false)
    end

    it 'is false with only an address on the location' do
      location.update!(street_address: '100 Main St', city_state_zip: 'Springfield, IL 62701')

      expect(described_class.new(venue).any?).to be(false)
    end

    it 'is false when the location has no blocks' do
      expect(described_class.new(venue).any?).to be(false)
    end

    it 'is false without a venue' do
      expect(described_class.new(nil).any?).to be(false)
    end
  end

  describe '#section?' do
    it 'is true with visit blocks and no street address' do
      location.update!(street_address: nil)
      FactoryBot.create(:visit_block, location: location)

      expect(described_class.new(venue).section?).to be(true)
    end

    it 'is true with a street address and no blocks' do
      location.update!(street_address: '100 Main St')

      expect(described_class.new(venue).section?).to be(true)
    end

    it 'is false with neither blocks nor a street address' do
      location.update!(street_address: '')

      expect(described_class.new(venue).section?).to be(false)
    end

    it 'is false without a venue' do
      expect(described_class.new(nil).section?).to be(false)
    end

    it 'is false with only ticket delivery blocks and no street address' do
      location.update!(street_address: nil)
      FactoryBot.create(:visit_block, :digital_ticket, location: location)
      FactoryBot.create(:visit_block, :non_digital_ticket, location: location)

      expect(described_class.new(venue).section?).to be(false)
    end

    it 'is true with only ticket delivery blocks and a street address' do
      location.update!(street_address: '100 Main St')
      FactoryBot.create(:visit_block, :digital_ticket, location: location)

      expect(described_class.new(venue).section?).to be(true)
    end
  end

  describe '#pickup_point' do
    it 'comes from the venue location' do
      expect(described_class.new(venue).pickup_point).to eq('front desk')
    end

    it 'falls back to the column default when the production has no venue' do
      expect(described_class.for(order_at(nil)).pickup_point).to eq('box office')
    end
  end

  describe '#location' do
    it 'is the venue location' do
      expect(described_class.new(venue).location).to eq(location)
    end

    it 'is nil without a venue' do
      expect(described_class.new(nil).location).to be_nil
    end
  end
end
