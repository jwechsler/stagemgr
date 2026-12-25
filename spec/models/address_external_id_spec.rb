require 'rails_helper'

# The External ID a theater keeps for a patron, as exports read it.
RSpec.describe Address, '#external_id' do
  let(:theater) { FactoryBot.create(:theater) }
  let(:other_theater) { FactoryBot.create(:theater) }
  let(:address) { FactoryBot.create(:address) }

  def tag(label, value, at: theater)
    AddressTag.create!(address: address, theater: at, tag_label: label, tag_value: value)
    address.reload
  end

  it 'reads the tag whatever capitals its label was typed with' do
    ['External ID', 'external id', 'EXTERNAL ID', ' External Id '].each do |label|
      address.address_tags.destroy_all
      tag(label, 'EXT-1')

      expect(address.external_id([theater.id])).to eq('EXT-1'), label.inspect
    end
  end

  it 'reads only the tag of a theater asked for' do
    tag('external id', 'EXT-OTHER', at: other_theater)

    expect(address.external_id([theater.id])).to eq('')
    expect(address.external_id([other_theater.id])).to eq('EXT-OTHER')
  end

  it 'leaves a tag with another label alone' do
    tag('External Partner', 'PARTNER')

    expect(address.external_id([theater.id])).to eq('')
  end
end
