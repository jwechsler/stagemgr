require 'rails_helper'

RSpec.describe Seat do
  let(:seat_map) { FactoryBot.create(:seat_map, seat_count: 0) }

  describe 'zone normalization and validation' do
    it 'defaults a blank zone to "A" (factory uses "")' do
      seat = FactoryBot.create(:seat, seat_map: seat_map, zone: '')
      expect(seat.zone).to eq('A')
    end

    it 'defaults a nil zone to "A"' do
      seat = FactoryBot.create(:seat, seat_map: seat_map, zone: nil)
      expect(seat.zone).to eq('A')
    end

    it 'strips and upcases the zone' do
      seat = FactoryBot.create(:seat, seat_map: seat_map, zone: ' b2 ')
      expect(seat.zone).to eq('B2')
    end

    it 'accepts 1-2 character A-Z/0-9 zones' do
      expect(FactoryBot.build(:seat, seat_map: seat_map, zone: 'A')).to be_valid
      expect(FactoryBot.build(:seat, seat_map: seat_map, zone: 'Z9')).to be_valid
    end

    it 'rejects the wildcard "*" on seats' do
      seat = FactoryBot.build(:seat, seat_map: seat_map, zone: '*')
      expect(seat).not_to be_valid
      expect(seat.errors[:zone]).to be_present
    end

    it 'rejects zones longer than 2 characters' do
      expect(FactoryBot.build(:seat, seat_map: seat_map, zone: 'ABC')).not_to be_valid
    end

    it 'rejects non-alphanumeric zones' do
      expect(FactoryBot.build(:seat, seat_map: seat_map, zone: 'A-')).not_to be_valid
    end
  end

  describe 'legacy compatibility' do
    it 'matches a wildcard ticket class regardless of zone (backfill regression)' do
      seat = FactoryBot.create(:seat, seat_map: seat_map) # factory zone '' -> normalized 'A'
      legacy_class = FactoryBot.create(:ticket_class)     # zone_id defaults to '*'
      expect(legacy_class.sellable_for_zone?(seat.zone)).to be true
    end
  end

  describe 'feature normalization and validation' do
    def seat_with(**attributes)
      FactoryBot.build(:seat, seat_map: seat_map, block_code: 'W1', **attributes)
    end

    %w[wheelchair removable overflow].each do |feature|
      it "accepts the feature #{feature}" do
        expect(seat_with(feature: feature)).to be_valid
      end
    end

    it 'downcases and strips a mixed-case, padded feature' do
      seat = seat_with(feature: '  WheelChair ')
      seat.validate

      expect(seat).to be_valid
      expect(seat.feature).to eq('wheelchair')
    end

    it 'stores a blank feature as nil' do
      seat = FactoryBot.create(:seat, seat_map: seat_map, feature: '   ')
      expect(seat.feature).to be_nil
    end

    it 'rejects an unknown feature with the allowed list in the message' do
      seat = seat_with(feature: 'Wheelchair accessible')

      expect(seat).not_to be_valid
      expect(seat.errors[:feature]).to eq(['must be one of wheelchair, removable, overflow (or blank)'])
    end
  end

  describe 'block code normalization and validation' do
    it 'upcases and strips the block code' do
      seat = FactoryBot.create(:seat, seat_map: seat_map, block_code: ' w1 ')
      expect(seat.block_code).to eq('W1')
    end

    it 'stores a blank block code as nil' do
      seat = FactoryBot.create(:seat, seat_map: seat_map, block_code: '  ')
      expect(seat.block_code).to be_nil
    end

    it 'accepts block codes of 1 to 4 letters or digits' do
      expect(FactoryBot.build(:seat, seat_map: seat_map, block_code: 'A')).to be_valid
      expect(FactoryBot.build(:seat, seat_map: seat_map, block_code: 'AB12')).to be_valid
    end

    it 'rejects a block code of 5 characters' do
      seat = FactoryBot.build(:seat, seat_map: seat_map, block_code: 'ABCDE')

      expect(seat).not_to be_valid
      expect(seat.errors[:block_code]).to eq(['must be 1-4 characters A-Z or 0-9'])
    end

    it 'rejects a block code with punctuation' do
      expect(FactoryBot.build(:seat, seat_map: seat_map, block_code: 'W-1')).not_to be_valid
    end

    it 'requires a block code on an overflow seat' do
      seat = FactoryBot.build(:seat, seat_map: seat_map, feature: 'overflow', block_code: ' ')

      expect(seat).not_to be_valid
      expect(seat.errors[:block_code]).to eq(['is required on an overflow seat'])
    end

    it 'does not require a block code on a wheelchair, removable or featureless seat' do
      [nil, 'wheelchair', 'removable'].each do |feature|
        expect(FactoryBot.build(:seat, seat_map: seat_map, feature: feature)).to be_valid
      end
    end
  end

  describe '#accessible? and #overflow?' do
    def seat_with(feature)
      FactoryBot.build(:seat, seat_map: seat_map, feature: feature, block_code: 'W1')
    end

    it 'is accessible for a wheelchair or removable seat' do
      expect(seat_with('wheelchair')).to be_accessible
      expect(seat_with('removable')).to be_accessible
    end

    it 'is not accessible for an overflow or featureless seat' do
      expect(seat_with('overflow')).not_to be_accessible
      expect(seat_with(nil)).not_to be_accessible
    end

    it 'draws the wheelchair icon for any featured seat but not a plain one' do
      %w[wheelchair removable overflow].each { |feature| expect(seat_with(feature)).to be_wheelchair_icon }
      expect(seat_with(nil)).not_to be_wheelchair_icon
    end

    it 'is overflow only for an overflow seat' do
      expect(seat_with('overflow')).to be_overflow
      [nil, 'wheelchair', 'removable'].each do |feature|
        expect(seat_with(feature)).not_to be_overflow
      end
    end
  end
end
