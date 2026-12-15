require 'rails_helper'

RSpec.describe Location, type: :model do
  describe 'validations' do
    it 'is valid from the factory' do
      expect(FactoryBot.build(:location)).to be_valid
    end

    it 'requires a name' do
      location = FactoryBot.build(:location, name: '')

      expect(location).not_to be_valid
      expect(location.errors[:name]).to be_present
    end

    it 'rejects a name already taken, whatever its case' do
      FactoryBot.create(:location, name: 'Main Building')
      location = FactoryBot.build(:location, name: 'MAIN building')

      expect(location).not_to be_valid
      expect(location.errors[:name]).to be_present
    end

    it 'requires a pickup point' do
      location = FactoryBot.build(:location, pickup_point: '')

      expect(location).not_to be_valid
      expect(location.errors[:pickup_point]).to be_present
    end

    it 'defaults the pickup point to the box office' do
      expect(Location.new.pickup_point).to eq('box office')
    end

    it 'accepts a doors-open time of zero or more whole minutes, or none' do
      [nil, 0, 30].each do |minutes|
        expect(FactoryBot.build(:location, doors_open_minutes_before: minutes)).to be_valid
      end
    end

    it 'rejects a negative doors-open time' do
      location = FactoryBot.build(:location, doors_open_minutes_before: -5)

      expect(location).not_to be_valid
      expect(location.errors[:doors_open_minutes_before]).to be_present
    end

    it 'rejects a fractional doors-open time' do
      location = FactoryBot.build(:location, doors_open_minutes_before: 2.5)

      expect(location).not_to be_valid
      expect(location.errors[:doors_open_minutes_before]).to be_present
    end

    it 'saves a blank ticket printer as nil' do
      location = FactoryBot.create(:location, ticket_printer: '')

      expect(location.reload.ticket_printer).to be_nil
    end

    it 'saves a whitespace-only ticket printer as nil' do
      location = FactoryBot.create(:location, ticket_printer: "  \t ")

      expect(location.reload.ticket_printer).to be_nil
    end

    it 'keeps a ticket printer handle stripped of surrounding whitespace' do
      location = FactoryBot.create(:location, ticket_printer: ' second_counter ')

      expect(location.reload.ticket_printer).to eq('second_counter')
    end

    it 'accepts and saves a ticket printer handle the config does not define' do
      Rails.configuration.x.tktprint = { 'service' => 'http://tktprint.test:3000', 'printers' => {} }
      location = FactoryBot.build(:location, ticket_printer: 'not_in_this_config')

      expect(location).to be_valid
      location.save!
      expect(location.reload.ticket_printer).to eq('not_in_this_config')
    end

    it 'lets the home location itself be saved again' do
      home = FactoryBot.create(:location, home: true)
      home.name = 'Renamed'

      expect(home).to be_valid
    end

    it 'refuses to clear home on the home location' do
      home = FactoryBot.create(:location, home: true)
      home.home = false

      expect(home).not_to be_valid
      expect(home.errors[:home]).to include('cannot be cleared; tick it on the location that should be home instead')
    end

    it 'creates a location that is not home' do
      FactoryBot.create(:location, home: true)
      location = FactoryBot.create(:location, home: false)

      expect(location).to be_valid
      expect(location).to be_persisted
    end

    it 'still saves other changes to the home location' do
      home = FactoryBot.create(:location, home: true)

      expect(home.update(name: 'Renamed', pickup_point: 'front desk', doors_open_minutes_before: 30)).to be true
      expect(home.reload.home).to be true
    end

    it 'allows any number of locations that are not home' do
      FactoryBot.create(:location, home: true)
      FactoryBot.create(:location)

      expect(FactoryBot.build(:location)).to be_valid
    end
  end

  describe 'moving home' do
    it 'moves home to another location marked home' do
      old_home = FactoryBot.create(:location, home: true)
      other = FactoryBot.create(:location)

      expect(other.update(home: true)).to be true

      expect(old_home.reload.home).to be false
      expect(Location.home).to eq(other)
      expect(Location.where(home: true).count).to eq(1)
    end

    it 'moves home to a new location created as home' do
      old_home = FactoryBot.create(:location, home: true)
      created = FactoryBot.create(:location, home: true)

      expect(old_home.reload.home).to be false
      expect(Location.home).to eq(created)
      expect(Location.where(home: true).count).to eq(1)
    end

    it 'just saves the first home when there is none yet' do
      FactoryBot.create(:location)
      first_home = FactoryBot.build(:location, home: true)

      expect(first_home.save).to be true
      expect(Location.home).to eq(first_home)
      expect(Location.where(home: true).count).to eq(1)
    end

    it 'leaves home where it was when the save fails' do
      old_home = FactoryBot.create(:location, home: true)
      other = FactoryBot.create(:location)

      expect(other.update(home: true, name: '')).to be false

      expect(old_home.reload.home).to be true
      expect(other.reload.home).to be false
      expect(Location.home).to eq(old_home)
    end

    it 'leaves the other home alone when the home location saves other changes' do
      home = FactoryBot.create(:location, home: true)
      other = FactoryBot.create(:location)
      updated_at = other.reload.updated_at

      home.update!(name: 'Renamed')

      expect(other.reload.updated_at).to eq(updated_at)
      expect(Location.home).to eq(home)
    end
  end

  describe '.home' do
    it 'is nil when no location is home' do
      FactoryBot.create(:location)

      expect(Location.home).to be_nil
    end

    it 'is the location flagged home' do
      FactoryBot.create(:location)
      home = FactoryBot.create(:location, home: true)

      expect(Location.home).to eq(home)
    end
  end

  describe '#full_address' do
    it 'joins both halves' do
      location = FactoryBot.build(:location, street_address: '1 Example Street', city_state_zip: 'Chicago, IL 60657')

      expect(location.full_address).to eq('1 Example Street, Chicago, IL 60657')
    end

    it 'is the street address alone when there is no city line' do
      location = FactoryBot.build(:location, street_address: '1 Example Street', city_state_zip: '')

      expect(location.full_address).to eq('1 Example Street')
    end

    it 'is the city line alone when there is no street address' do
      location = FactoryBot.build(:location, city_state_zip: 'Chicago, IL 60657')

      expect(location.full_address).to eq('Chicago, IL 60657')
    end

    it 'is nil when neither half is set' do
      expect(FactoryBot.build(:location).full_address).to be_nil
    end
  end

  describe 'deletion' do
    it 'is refused while venues belong to it' do
      location = FactoryBot.create(:location)
      FactoryBot.create(:venue, location: location)

      expect(location.destroy).to be false
      expect(location.errors[:base]).to be_present
      expect(Location.exists?(location.id)).to be true
    end

    it 'destroys its visit blocks with it' do
      location = FactoryBot.create(:location)
      FactoryBot.create_list(:visit_block, 2, location: location)

      expect { location.destroy! }.to change(VisitBlock, :count).by(-2)
    end
  end

  describe 'name in running text' do
    {
      'The Annex' => ['the Annex', 'The Annex'],
      'the Annex' => ['the Annex', 'The Annex'],
      'THE Annex' => ['the Annex', 'The Annex'],
      'A Red Orchid Theatre' => ['a Red Orchid Theatre', 'A Red Orchid Theatre'],
      'an Old Barn' => ['an Old Barn', 'An Old Barn']
    }.each do |stored, (in_sentence, standalone)|
      it "reads #{stored.inspect} as #{in_sentence.inspect} mid-sentence and #{standalone.inspect} standalone" do
        location = Location.new(name: stored)

        expect(location.name_in_sentence).to eq(in_sentence)
        expect(location.standalone_name).to eq(standalone)
      end
    end

    ['Theater Wit', 'Annex Hall', 'Theatre Aspen', 'Andersonville Hall', 'Thé Annex'].each do |stored|
      it "returns #{stored.inspect} unchanged from both" do
        location = Location.new(name: stored)

        expect(location.name_in_sentence).to eq(stored)
        expect(location.standalone_name).to eq(stored)
      end
    end

    it 'treats a name that is only an article as an article' do
      location = Location.new(name: 'The')

      expect(location.name_in_sentence).to eq('the')
      expect(location.standalone_name).to eq('The')
    end

    it 'returns a blank name as is' do
      expect(Location.new(name: nil).name_in_sentence).to be_nil
      expect(Location.new(name: '').standalone_name).to eq('')
    end

    it 'leaves name and to_s as stored' do
      location = Location.new(name: 'the Annex')

      expect(location.name).to eq('the Annex')
      expect(location.to_s).to eq('the Annex')
    end

    it 'keeps the article helper private' do
      expect(Location.private_method_defined?(:with_leading_article)).to be(true)
    end
  end

  describe '#named_like?' do
    let(:location) { Location.new(name: 'Theater Wit') }

    it 'is true for the same name' do
      expect(location.named_like?('Theater Wit')).to be(true)
    end

    it 'ignores case' do
      expect(location.named_like?('theater WIT')).to be(true)
    end

    it 'ignores surrounding whitespace on either side' do
      expect(location.named_like?('Theater Wit ')).to be(true)
      expect(Location.new(name: 'Theater Wit ').named_like?('Theater Wit')).to be(true)
    end

    it 'ignores a leading article on the other name' do
      expect(Location.new(name: 'Annex').named_like?('The Annex')).to be(true)
    end

    it 'ignores a leading article on the location name' do
      expect(Location.new(name: 'The Annex').named_like?('Annex')).to be(true)
      expect(Location.new(name: 'an Annex').named_like?('the Annex')).to be(true)
    end

    it 'is false for different names' do
      expect(location.named_like?('Second City')).to be(false)
    end

    it 'is false for a blank other name' do
      expect(location.named_like?(nil)).to be(false)
      expect(location.named_like?('  ')).to be(false)
    end

    it 'is false when the location name is blank' do
      expect(Location.new(name: nil).named_like?('Theater Wit')).to be(false)
    end

    it 'is false when a name only starts with the other' do
      expect(location.named_like?('Theater Wit Studio')).to be(false)
      expect(Location.new(name: 'Theater Wit Studio').named_like?('Theater Wit')).to be(false)
    end
  end
end
