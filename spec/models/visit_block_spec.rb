require 'rails_helper'

RSpec.describe VisitBlock, type: :model do
  let(:location) { FactoryBot.create(:location, home: true) }
  let(:other_location) { FactoryBot.create(:location) }

  def block(**attrs)
    FactoryBot.create(:visit_block, { location: location }.merge(attrs))
  end

  def positions(of_location)
    VisitBlock.where(location: of_location).order(:position, :id).pluck(:id)
  end

  describe 'validations' do
    it 'is valid from the factory' do
      expect(FactoryBot.build(:visit_block)).to be_valid
    end

    it 'defaults to an active text block' do
      new_block = VisitBlock.new

      expect(new_block).to be_text
      expect(new_block).to be_active
    end

    it 'rejects an unknown kind' do
      new_block = FactoryBot.build(:visit_block, kind: 'video')

      expect(new_block).not_to be_valid
      expect(new_block.errors[:kind]).to be_present
    end

    it 'rejects an unknown status' do
      new_block = FactoryBot.build(:visit_block, status: 'Archived')

      expect(new_block).not_to be_valid
      expect(new_block.errors[:status]).to be_present
    end

    it 'requires a title' do
      new_block = FactoryBot.build(:visit_block, title: '')

      expect(new_block).not_to be_valid
      expect(new_block.errors[:title]).to be_present
    end

    it 'requires a body for a text block' do
      new_block = FactoryBot.build(:visit_block, body: '')

      expect(new_block).not_to be_valid
      expect(new_block.errors[:body]).to be_present
    end

    it 'does not require a body for the seating policy block' do
      expect(FactoryBot.build(:visit_block, :seating_policy)).to be_valid
    end

    it 'accepts venues at its own location' do
      venue = FactoryBot.create(:venue, location: location)

      expect(FactoryBot.build(:visit_block, location: location, venues: [venue])).to be_valid
    end

    it 'rejects a venue at another location' do
      here = FactoryBot.create(:venue, location: location)
      elsewhere = FactoryBot.create(:venue, location: other_location)
      new_block = FactoryBot.build(:visit_block, location: location, venues: [here, elsewhere])

      expect(new_block).not_to be_valid
      expect(new_block.errors[:venues]).to be_present
    end
  end

  describe 'placement on create' do
    it 'puts each new block last at its own location' do
      first = block
      second = block
      elsewhere = block(location: other_location)

      expect([first.position, second.position]).to eq([1, 2])
      expect(elsewhere.position).to eq(1)
    end

    it 'places a new block after the highest position even when positions are gapped' do
      block.update_columns(position: 7)

      expect(block.position).to eq(8)
    end
  end

  describe '.for_venue' do
    let(:venue) { FactoryBot.create(:venue, location: location) }
    let(:sibling) { FactoryBot.create(:venue, location: location) }
    let(:away_venue) { FactoryBot.create(:venue, location: other_location) }

    let!(:limited_to_venue) { block(venues: [venue]) }
    let!(:unrestricted) { block }
    let!(:limited_to_sibling) { block(venues: [sibling]) }
    let!(:shared) { block(venues: [venue, sibling]) }
    let!(:inactive) { block(status: VisitBlock::INACTIVE) }
    let!(:other_locations_block) { block(location: other_location) }

    it 'returns the unrestricted blocks and those limited to the venue, in position order' do
      expect(VisitBlock.for_venue(venue).to_a).to eq([limited_to_venue, unrestricted, shared])
    end

    it 'leaves out blocks limited to another venue at the same location' do
      expect(VisitBlock.for_venue(venue)).not_to include(limited_to_sibling)
      expect(VisitBlock.for_venue(sibling).to_a).to eq([unrestricted, limited_to_sibling, shared])
    end

    it 'leaves out inactive blocks' do
      expect(VisitBlock.for_venue(venue)).not_to include(inactive)
    end

    it "leaves out another location's blocks" do
      expect(VisitBlock.for_venue(venue)).not_to include(other_locations_block)
      expect(VisitBlock.for_venue(away_venue).to_a).to eq([other_locations_block])
    end

    it 'follows the position order after a reorder' do
      3.times { shared.move_up! }

      expect(VisitBlock.for_venue(venue).to_a).to eq([shared, limited_to_venue, unrestricted])
    end
  end

  describe '#applies_to?' do
    let(:venue) { FactoryBot.create(:venue, location: location) }
    let(:sibling) { FactoryBot.create(:venue, location: location) }

    it 'applies to every venue when no venues are selected' do
      expect(block.applies_to?(venue)).to be true
      expect(block.applies_to?(sibling)).to be true
    end

    it 'applies only to the selected venues' do
      limited = block(venues: [venue])

      expect(limited.applies_to?(venue)).to be true
      expect(limited.applies_to?(sibling)).to be false
    end
  end

  describe 'reordering' do
    let!(:first) { block }
    let!(:second) { block }
    let!(:third) { block }

    it 'swaps a block with the one above it' do
      expect(second.move_up!).to be true
      expect(positions(location)).to eq([second.id, first.id, third.id])
    end

    it 'swaps a block with the one below it' do
      expect(second.move_down!).to be true
      expect(positions(location)).to eq([first.id, third.id, second.id])
    end

    it 'keeps the moved record in step with the database' do
      second.move_up!

      expect(second.position).to eq(second.reload.position)
      expect(second).not_to be_changed
    end

    it 'returns false and changes nothing when moving the top block up' do
      before = VisitBlock.where(location: location).order(:id).pluck(:position)

      expect(first.move_up!).to be false
      expect(VisitBlock.where(location: location).order(:id).pluck(:position)).to eq(before)
    end

    it 'returns false and changes nothing when moving the bottom block down' do
      before = VisitBlock.where(location: location).order(:id).pluck(:position)

      expect(third.move_down!).to be false
      expect(VisitBlock.where(location: location).order(:id).pluck(:position)).to eq(before)
    end

    it 'moves a block when every position is tied' do
      VisitBlock.where(location: location).update_all(position: 0)

      expect(third.move_up!).to be true
      expect(positions(location)).to eq([first.id, third.id, second.id])
      expect(VisitBlock.where(location: location).order(:position).pluck(:position)).to eq([1, 2, 3])
    end

    it 'moves a block when positions are gapped' do
      first.update_columns(position: 10)
      second.update_columns(position: 20)
      third.update_columns(position: 30)

      expect(first.move_down!).to be true
      expect(positions(location)).to eq([second.id, first.id, third.id])
    end

    it "does not disturb another location's blocks" do
      away = [block(location: other_location), block(location: other_location)]
      away.last.update_columns(position: 5)
      before = VisitBlock.where(location: other_location).order(:id).pluck(:id, :position)

      third.move_up!
      first.move_down!

      expect(VisitBlock.where(location: other_location).order(:id).pluck(:id, :position)).to eq(before)
    end
  end
end
