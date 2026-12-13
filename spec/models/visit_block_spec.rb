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

    it 'defaults to a text block' do
      expect(VisitBlock.new).to be_text
    end

    it 'rejects an unknown kind' do
      new_block = FactoryBot.build(:visit_block, kind: 'video')

      expect(new_block).not_to be_valid
      expect(new_block.errors[:kind]).to be_present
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

    it 'requires a body for a digital ticket block' do
      new_block = FactoryBot.build(:visit_block, :digital_ticket, body: '')

      expect(new_block).not_to be_valid
      expect(new_block.errors[:body]).to be_present
    end

    it 'is valid as a digital ticket block from the factory trait' do
      digital = FactoryBot.build(:visit_block, :digital_ticket)

      expect(digital).to be_valid
      expect(digital).to be_digital_ticket
      expect(digital).not_to be_text
    end

    it 'is valid as a non-digital ticket block from the factory trait' do
      non_digital = FactoryBot.build(:visit_block, :non_digital_ticket)

      expect(non_digital).to be_valid
      expect(non_digital).to be_non_digital_ticket
      expect(non_digital).not_to be_digital_ticket
      expect(non_digital).not_to be_text
    end

    it 'requires a body for a non-digital ticket block' do
      new_block = FactoryBot.build(:visit_block, :non_digital_ticket, body: '')

      expect(new_block).not_to be_valid
      expect(new_block.errors[:body]).to be_present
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

  describe 'one seating policy block per location' do
    let!(:existing) { block(kind: VisitBlock::SEATING_POLICY, body: nil) }

    it 'rejects a second seating policy block at the same location' do
      second = FactoryBot.build(:visit_block, :seating_policy, location: location)

      expect(second).not_to be_valid
      expect(second.errors[:kind]).to include('this location already has a seating and admission block')
    end

    it 'allows a seating policy block at another location' do
      expect(FactoryBot.build(:visit_block, :seating_policy, location: other_location)).to be_valid
    end

    it 'lets the existing seating policy block be saved again' do
      existing.title = 'Seating and late arrival'

      expect(existing.save).to be true
    end

    it 'still allows text blocks alongside it' do
      expect(FactoryBot.build(:visit_block, location: location)).to be_valid
    end
  end

  describe 'one digital ticket block per venue' do
    let(:venue) { FactoryBot.create(:venue, location: location) }
    let(:sibling) { FactoryBot.create(:venue, location: location) }
    let(:overlap_message) { 'overlap another digital ticket block; a venue can have only one' }

    def digital(**attrs)
      FactoryBot.build(:visit_block, :digital_ticket, { location: location }.merge(attrs))
    end

    it 'rejects a second all-venues digital block at the same location' do
      digital.save!
      second = digital

      expect(second).not_to be_valid
      expect(second.errors[:venues]).to include(overlap_message)
    end

    it 'rejects a venue-limited digital block when an all-venues one exists' do
      digital.save!
      limited = digital(venues: [venue])

      expect(limited).not_to be_valid
      expect(limited.errors[:venues]).to include(overlap_message)
    end

    it 'rejects an all-venues digital block when a venue-limited one exists' do
      digital(venues: [venue]).save!
      everywhere = digital

      expect(everywhere).not_to be_valid
      expect(everywhere.errors[:venues]).to include(overlap_message)
    end

    it 'rejects two venue-limited digital blocks that share a venue' do
      digital(venues: [venue, sibling]).save!
      overlapping = digital(venues: [sibling])

      expect(overlapping).not_to be_valid
      expect(overlapping.errors[:venues]).to include(overlap_message)
    end

    it 'allows two venue-limited digital blocks for different venues' do
      digital(venues: [venue]).save!

      expect(digital(venues: [sibling])).to be_valid
    end

    it 'lets an existing digital block be saved again without conflicting with itself' do
      existing = digital
      existing.save!
      existing.title = 'Your digital ticket'

      expect(existing.save).to be true
    end

    it 'lets an existing venue-limited digital block be saved again' do
      existing = digital(venues: [venue])
      existing.save!
      existing.body = 'Updated wording'

      expect(existing.save).to be true
    end

    it 'allows digital blocks at different locations' do
      digital.save!

      expect(digital(location: other_location)).to be_valid
    end

    it 'does not count text or seating policy blocks as conflicts' do
      block
      block(kind: VisitBlock::SEATING_POLICY, body: nil)

      expect(digital).to be_valid
    end

    it 'does not stop text blocks being added beside a digital block' do
      digital.save!

      expect(FactoryBot.build(:visit_block, location: location)).to be_valid
    end
  end

  describe '#ticket_delivery?' do
    it 'is true for digital and non-digital ticket blocks' do
      expect(FactoryBot.build(:visit_block, :digital_ticket)).to be_ticket_delivery
      expect(FactoryBot.build(:visit_block, :non_digital_ticket)).to be_ticket_delivery
    end

    it 'is false for text and seating policy blocks' do
      expect(FactoryBot.build(:visit_block)).not_to be_ticket_delivery
      expect(FactoryBot.build(:visit_block, :seating_policy)).not_to be_ticket_delivery
    end
  end

  describe 'one non-digital ticket block per venue' do
    let(:venue) { FactoryBot.create(:venue, location: location) }
    let(:sibling) { FactoryBot.create(:venue, location: location) }
    let(:overlap_message) { 'overlap another non-digital ticket block; a venue can have only one' }

    def non_digital(**attrs)
      FactoryBot.build(:visit_block, :non_digital_ticket, { location: location }.merge(attrs))
    end

    it 'rejects a second all-venues non-digital block at the same location' do
      non_digital.save!
      second = non_digital

      expect(second).not_to be_valid
      expect(second.errors[:venues]).to include(overlap_message)
    end

    it 'rejects a venue-limited non-digital block when an all-venues one exists' do
      non_digital.save!
      limited = non_digital(venues: [venue])

      expect(limited).not_to be_valid
      expect(limited.errors[:venues]).to include(overlap_message)
    end

    it 'rejects two venue-limited non-digital blocks that share a venue' do
      non_digital(venues: [venue, sibling]).save!
      overlapping = non_digital(venues: [sibling])

      expect(overlapping).not_to be_valid
      expect(overlapping.errors[:venues]).to include(overlap_message)
    end

    it 'allows two venue-limited non-digital blocks for different venues' do
      non_digital(venues: [venue]).save!

      expect(non_digital(venues: [sibling])).to be_valid
    end

    it 'lets a digital and a non-digital block apply to the same venue' do
      digital = FactoryBot.create(:visit_block, :digital_ticket, location: location, venues: [venue])
      pickup = non_digital(venues: [venue])

      expect(pickup).to be_valid
      pickup.save!
      expect(digital.reload).to be_valid
    end

    it 'lets an all-venues digital block be added beside an all-venues non-digital one' do
      non_digital.save!
      digital = FactoryBot.build(:visit_block, :digital_ticket, location: location)

      expect(digital).to be_valid
    end

    it 'still names the digital kind in the digital overlap message' do
      FactoryBot.create(:visit_block, :digital_ticket, location: location)
      second = FactoryBot.build(:visit_block, :digital_ticket, location: location)

      expect(second).not_to be_valid
      expect(second.errors[:venues]).to eq(['overlap another digital ticket block; a venue can have only one'])
    end
  end

  describe '.partition_delivery' do
    it 'returns delivery blocks (digital first) and ordered blocks in the order given' do
      text_a = block(title: 'A')
      pickup = FactoryBot.create(:visit_block, :non_digital_ticket, location: location, title: 'Pickup')
      text_b = block(title: 'B')
      digital = FactoryBot.create(:visit_block, :digital_ticket, location: location, title: 'Ticket')

      delivery, ordered = VisitBlock.partition_delivery([text_a, pickup, text_b, digital])

      expect(delivery).to eq([digital, pickup])
      expect(ordered).to eq([text_a, text_b])
    end

    it 'keeps ordered blocks in the given order, not by position' do
      first = block(title: 'First')
      second = block(title: 'Second')

      expect(VisitBlock.partition_delivery([second, first]).last).to eq([second, first])
    end

    it 'returns two empty lists for empty input' do
      expect(VisitBlock.partition_delivery([])).to eq([[], []])
    end
  end

  describe '.digital_ticket_for' do
    let(:venue) { FactoryBot.create(:venue, location: location) }
    let(:sibling) { FactoryBot.create(:venue, location: location) }

    it 'returns an all-venues digital block' do
      everywhere = block(kind: VisitBlock::DIGITAL_TICKET)

      expect(VisitBlock.digital_ticket_for(venue)).to eq(everywhere)
    end

    it 'returns a digital block limited to the venue' do
      mine = block(kind: VisitBlock::DIGITAL_TICKET, venues: [venue])

      expect(VisitBlock.digital_ticket_for(venue)).to eq(mine)
    end

    it 'returns nil when the only digital block is limited to another venue' do
      block(kind: VisitBlock::DIGITAL_TICKET, venues: [sibling])

      expect(VisitBlock.digital_ticket_for(venue)).to be_nil
    end

    it 'returns nil when the location has only text and seating policy blocks' do
      block
      block(kind: VisitBlock::SEATING_POLICY, body: nil)

      expect(VisitBlock.digital_ticket_for(venue)).to be_nil
    end

    it "ignores another location's digital block" do
      block(kind: VisitBlock::DIGITAL_TICKET, location: other_location)

      expect(VisitBlock.digital_ticket_for(venue)).to be_nil
    end
  end

  describe '#venue_scope' do
    let(:venue) { FactoryBot.create(:venue, location: location) }
    let(:sibling) { FactoryBot.create(:venue, location: location) }

    it 'reads all for a block with no venues' do
      expect(block.venue_scope).to eq(VisitBlock::ALL_VENUES)
    end

    it 'reads some for a block limited to venues' do
      expect(block(venues: [venue]).reload.venue_scope).to eq(VisitBlock::SOME_VENUES)
    end

    it 'clears the selected venues when set to all' do
      limited = block(venues: [venue, sibling])

      limited.update!(venue_scope: VisitBlock::ALL_VENUES)

      expect(limited.reload.venues).to be_empty
      expect(limited.venue_scope).to eq(VisitBlock::ALL_VENUES)
    end

    it 'is invalid when set to some with no venues selected' do
      new_block = FactoryBot.build(:visit_block, location: location, venue_scope: VisitBlock::SOME_VENUES)

      expect(new_block).not_to be_valid
      expect(new_block.errors[:venues]).to include('choose at least one venue, or apply the block to all venues')
    end

    it 'keeps the selected venues when set to some' do
      new_block = FactoryBot.build(:visit_block, location: location, venue_scope: VisitBlock::SOME_VENUES,
                                                 venues: [venue])

      expect(new_block.save).to be true
      expect(new_block.reload.venues).to eq([venue])
    end

    it 'clears venues whether venue_scope all is assigned before or after venue_ids' do
      scope_first = VisitBlock.new(location: location, title: 'Scope first', body: 'Text')
      scope_first.assign_attributes(venue_scope: VisitBlock::ALL_VENUES, venue_ids: [venue.id])
      ids_first = VisitBlock.new(location: location, title: 'Ids first', body: 'Text')
      ids_first.assign_attributes(venue_ids: [venue.id], venue_scope: VisitBlock::ALL_VENUES)

      [scope_first, ids_first].each do |new_block|
        expect(new_block.save).to be true
        expect(new_block.reload.venues).to be_empty
      end
    end

    it 'keeps venues whether venue_scope some is assigned before or after venue_ids' do
      scope_first = VisitBlock.new(location: location, title: 'Scope first', body: 'Text')
      scope_first.assign_attributes(venue_scope: VisitBlock::SOME_VENUES, venue_ids: [venue.id])
      ids_first = VisitBlock.new(location: location, title: 'Ids first', body: 'Text')
      ids_first.assign_attributes(venue_ids: [venue.id], venue_scope: VisitBlock::SOME_VENUES)

      [scope_first, ids_first].each do |new_block|
        expect(new_block.save).to be true
        expect(new_block.reload.venues).to eq([venue])
      end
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
    let!(:other_locations_block) { block(location: other_location) }

    it 'returns the unrestricted blocks and those limited to the venue, in position order' do
      expect(VisitBlock.for_venue(venue).to_a).to eq([limited_to_venue, unrestricted, shared])
    end

    it 'leaves out blocks limited to another venue at the same location' do
      expect(VisitBlock.for_venue(venue)).not_to include(limited_to_sibling)
      expect(VisitBlock.for_venue(sibling).to_a).to eq([unrestricted, limited_to_sibling, shared])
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

    it 'moves a block up when another block at the location is invalid, renumbering 1..n' do
      first.update_columns(position: 10)
      second.update_columns(position: 20, title: '')
      third.update_columns(position: 30)

      expect(second.reload).not_to be_valid
      expect(third.move_up!).to be true
      expect(positions(location)).to eq([first.id, third.id, second.id])
      expect(VisitBlock.where(location: location).order(:position).pluck(:position)).to eq([1, 2, 3])
    end

    it 'moves a block down when another block names a venue at a different location' do
      away_venue = FactoryBot.create(:venue, location: other_location)
      VisitBlock.connection.execute(
        "INSERT INTO visit_blocks_venues (visit_block_id, venue_id) VALUES (#{first.id}, #{away_venue.id})"
      )
      VisitBlock.where(location: location).update_all(position: 0)

      expect(first.reload).not_to be_valid
      expect(second.move_down!).to be true
      expect(positions(location)).to eq([first.id, third.id, second.id])
      expect(VisitBlock.where(location: location).order(:position).pluck(:position)).to eq([1, 2, 3])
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

  describe 'reordering around a digital ticket block' do
    let!(:text_a) { block }
    let!(:digital) { block(kind: VisitBlock::DIGITAL_TICKET) }
    let!(:text_b) { block }

    def non_digital_positions
      VisitBlock.where(location: location).where.not(kind: VisitBlock::DIGITAL_TICKET).order(:position, :id)
    end

    it 'moves a text block up past the digital block, before the text block above it' do
      expect(text_b.move_up!).to be true
      expect(non_digital_positions.pluck(:id)).to eq([text_b.id, text_a.id])
    end

    it 'does not let the first text block move up into the digital block' do
      expect(text_a.move_up!).to be false
      expect(non_digital_positions.pluck(:id)).to eq([text_a.id, text_b.id])
    end

    it 'never changes the digital block' do
      before = digital.reload.attributes.slice('position', 'updated_at')

      text_b.move_up!
      text_b.move_down!
      text_a.move_down!

      expect(digital.reload.attributes.slice('position', 'updated_at')).to eq(before)
    end

    it 'renumbers the non-digital blocks 1..n' do
      text_a.update_columns(position: 10)
      text_b.update_columns(position: 30)

      text_b.move_up!

      expect(non_digital_positions.pluck(:position)).to eq([1, 2])
    end
  end

  describe 'reordering around a non-digital ticket block' do
    let!(:text_a) { block }
    let!(:pickup) { block(kind: VisitBlock::NON_DIGITAL_TICKET) }
    let!(:text_b) { block }

    def text_positions
      VisitBlock.where(location: location).where.not(kind: VisitBlock::TICKET_DELIVERY_KINDS).order(:position, :id)
    end

    it 'moves a text block up past the non-digital block, before the text block above it' do
      expect(text_b.move_up!).to be true
      expect(text_positions.pluck(:id)).to eq([text_b.id, text_a.id])
    end

    it 'moves a text block down past the non-digital block, after the text block below it' do
      expect(text_a.move_down!).to be true
      expect(text_positions.pluck(:id)).to eq([text_b.id, text_a.id])
    end

    it 'does not let the first text block move up into the non-digital block' do
      expect(text_a.move_up!).to be false
      expect(text_positions.pluck(:id)).to eq([text_a.id, text_b.id])
    end

    it 'never changes the non-digital block' do
      before = pickup.reload.attributes.slice('position', 'updated_at')

      text_b.move_up!
      text_b.move_down!
      text_a.move_down!

      expect(pickup.reload.attributes.slice('position', 'updated_at')).to eq(before)
    end
  end
end
