require 'rails_helper'

# Two records of the same patron merge into the older one. The newer record's
# values replace the older record's, but a field left blank on the newer
# record never does: the merge loses no information.
RSpec.describe Address, 'merging a record with blank fields' do
  include_context 'auto-fulfilling print service'

  let(:full) do
    { email: 'pat.keeper@example.com', first_name: 'Pat', last_name: 'Keeper', full_name: 'Pat Keeper',
      line1: '12 Oak St', line2: 'Apt 4', city: 'Springfield', state: 'IL', zipcode: '62701', phone: '555-0199' }
  end
  let(:kept) { full.keys }

  let!(:keeper) { FactoryBot.create(:address, **full) }

  # A stored record whose email, names and street address are all blank.
  def blank_record(blank = nil)
    record = FactoryBot.create(:address)
    record.update_columns(kept.index_with { blank })
    record.reload
  end

  def kept_values
    keeper.reload.attributes.symbolize_keys.slice(*kept)
  end

  it 'keeps every value when the newer record is blank throughout' do
    newer = blank_record
    before = kept_values

    keeper.merge_and_purge(newer)

    expect(kept_values).to eq(before)
    expect(described_class.exists?(newer.id)).to be(false)
  end

  [nil, ''].each do |blank|
    it "keeps the email, names and street address when they are #{blank.inspect} on the newer record" do
      newer = blank_record(blank)
      before = kept_values

      keeper.update_from(newer)
      keeper.save!

      expect(kept_values).to eq(before)
    end
  end

  it 'takes the values the newer record has and keeps the rest' do
    newer = FactoryBot.create(:address, full_name: 'Pat Keeper', first_name: 'Pat', last_name: 'Keeper',
                                        email: full[:email], line1: nil, line2: nil, city: nil, state: nil,
                                        zipcode: nil, phone: '555-0111')
    order = FactoryBot.create(:ticket_order, :for_a_single_ticket, :paid_with_cash, address: newer)
    before = kept_values

    keeper.merge_and_purge(newer)

    expect(kept_values).to eq(before.merge(phone: '555-0111'))
    expect(order.reload.address_id).to eq(keeper.id)
    expect(described_class.exists?(newer.id)).to be(false)
  end

  it 'keeps them when the hourly duplicate job merges the records' do
    newer = FactoryBot.create(:address, full_name: 'Pat Keeper', email: full[:email], line1: nil, line2: nil,
                                        city: nil, state: nil, zipcode: nil, phone: nil)
    before = kept_values

    ConsolidateDuplicateAddresses.perform

    expect(described_class.exists?(newer.id)).to be(false)
    expect(kept_values).to eq(before)
  end

  it "keeps them when an order's patron is linked to the record already on file" do
    newer = FactoryBot.create(:address, full_name: 'Pat Keeper', email: full[:email], line1: nil, line2: nil,
                                        city: nil, state: nil, zipcode: nil, phone: nil)
    order = FactoryBot.create(:ticket_order, :for_a_single_ticket, :paid_with_cash, address: newer)
    before = kept_values

    order.link_to_address_of_record

    expect(order.reload.address_id).to eq(keeper.id)
    expect(described_class.exists?(newer.id)).to be(false)
    expect(kept_values).to eq(before)
  end
end
