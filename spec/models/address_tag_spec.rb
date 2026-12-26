# frozen_string_literal: true

require 'rails_helper'

RSpec.describe AddressTag do
  let!(:house) { Theater.default_theater || FactoryBot.create(:theater, theater_class: Theater::DEFAULT) }
  let(:other_theater) { FactoryBot.create(:theater, theater_class: Theater::RESIDENT) }
  let(:address) { FactoryBot.create(:address) }

  def tag(label, theater)
    address.address_tags.create!(tag_label: label, tag_value: '42', theater: theater)
  end

  describe '.lgl' do
    it "includes only the default theater's tags with that label" do
      wanted = tag(described_class::LGL_ID, house)
      tag(described_class::LGL_ID, other_theater)
      tag(described_class::LGL_REVIEW, house)

      expect(described_class.lgl(described_class::LGL_ID)).to contain_exactly(wanted)
    end

    it 'is empty when there is no default theater' do
      tag(described_class::LGL_ID, house)
      allow(Theater).to receive(:default_theater).and_return(nil)

      expect(described_class.lgl(described_class::LGL_ID)).to be_empty
    end
  end

  describe '.lgl_theater_id!' do
    it 'answers the default theater id' do
      expect(described_class.lgl_theater_id!).to eq(house.id)
    end

    it 'raises RecordNotFound when there is no default theater' do
      allow(Theater).to receive(:default_theater).and_return(nil)

      expect { described_class.lgl_theater_id! }
        .to raise_error(ActiveRecord::RecordNotFound, 'LGL tags need a default theater')
    end
  end

  describe 'the staff-only labels' do
    it 'are the donor-system labels' do
      expect(described_class::STAFF_ONLY_LABELS)
        .to contain_exactly('LGL ID', 'LGL Review', 'LGL Lapsed')
    end

    it 'are recognised whatever their case or surrounding spaces' do
      ['LGL ID', 'lgl id', ' LGL Review ', 'lgl lapsed', 'LGL LAPSED'].each do |label|
        expect(described_class.staff_only_label?(label)).to be(true), label
        expect(described_class.new(tag_label: label).staff_only?).to be(true), label
      end
    end

    it 'are recognised in any spelling the database reads as one of them' do
      ['LGL ÍD', 'lgl íd', 'ＬＧＬ ＩＤ', 'LGL Réview', 'LGL Lapsëd'].each do |label|
        address = FactoryBot.create(:address)
        tag = described_class.create!(address: address, tag_label: label, tag_value: '1')

        expect(described_class.where(tag_label: described_class::STAFF_ONLY_LABELS)).to include(tag), label
        expect(described_class.staff_only_label?(label)).to be(true), label
      end
    end

    it 'do not include an accented label the database reads as an ordinary one' do
      ['Amis du théâtre', 'LGL Íd 2', 'Éxternal'].each do |label|
        expect(described_class.staff_only_label?(label)).to be(false), label
      end
    end

    it 'do not include other labels' do
      [nil, '', 'Friends', 'LGL', 'LGL ID 2', 'External'].each do |label|
        expect(described_class.staff_only_label?(label)).to be(false), label.inspect
      end
    end

    it "do not include the External ID, which a theater's own users keep" do
      ['External ID', 'external id', ' EXTERNAL ID ', 'Externál ID'].each do |label|
        expect(described_class.staff_only_label?(label)).to be(false), label
        expect(described_class.new(tag_label: label).staff_only?).to be(false), label
      end
    end
  end
end
