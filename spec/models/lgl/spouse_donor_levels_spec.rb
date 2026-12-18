require 'rails_helper'

RSpec.describe Lgl::SpouseDonorLevels do
  let!(:house) { Theater.default_theater || FactoryBot.create(:theater, theater_class: Theater::DEFAULT) }
  let(:client) { instance_double(Lgl::Client) }
  let(:records) { {} }

  before do
    allow(Lgl).to receive(:enabled?).and_return(true)
    allow(client).to receive(:constituents_with_relationships) { records.values }
  end

  def donor(lgl_id, last = 'Gold', current = 'Silver')
    described_class::Donor.new(lgl_id: lgl_id, last_tier: last, current_tier: current)
  end

  def spouse_link(from, to, name: 'Spouse/Partner')
    { 'id' => 1, 'relationship_type_id' => 97, 'constituent_id' => from.to_i,
      'related_constituent_id' => to.to_i, 'name' => name }
  end

  def constituent(id, relationships: [], external: nil, **extra)
    records[id] = { 'id' => id.to_i, 'is_org' => false, 'external_constituent_id' => external,
                    'relationships' => relationships }.merge(extra.transform_keys(&:to_s))
  end

  def tagged_customer(lgl_id, **attrs)
    address = FactoryBot.create(:address, **attrs)
    address.address_tags.create!(tag_label: AddressTag::LGL_ID, tag_value: lgl_id, theater_id: house.id)
    address
  end

  def tiers(address)
    address.reload.values_at(:donor_tier_for_last_fiscal_year, :donor_tier_for_current_fiscal_year)
  end

  def call(donors, seen_ids: Set.new)
    described_class.call(donors, seen_ids: seen_ids, client: client)
  end

  it "gives a tagged spouse's customer the donor's two tiers and reports it as seen and updated" do
    spouse = tagged_customer('200')
    constituent('100', relationships: [spouse_link('100', '200')])

    result = call([donor('100')])

    expect(tiers(spouse)).to eq(%w[Gold Silver])
    expect(result.seen_ids).to eq(Set[spouse.id])
    expect(result.counts).to eq(spouse_updated: 1)
    expect(result.unplaced_lgl_ids).to eq([])
    expect(result).not_to be_failed
  end

  it 'counts a spouse who already has the tiers as unchanged' do
    spouse = tagged_customer('200', donor_tier_for_last_fiscal_year: 'Gold',
                                    donor_tier_for_current_fiscal_year: 'Silver')
    constituent('100', relationships: [spouse_link('100', '200')])

    result = call([donor('100')])

    expect(result.counts).to eq(spouse_unchanged: 1)
    expect(result.seen_ids).to eq(Set[spouse.id])
  end

  it "finds the spouse's customer by External constituent ID when no address is tagged" do
    spouse = FactoryBot.create(:address)
    constituent('100', relationships: [spouse_link('100', '200')])
    constituent('200', external: spouse.id.to_s)

    result = call([donor('100')])

    expect(tiers(spouse)).to eq(%w[Gold Silver])
    expect(result.seen_ids).to eq(Set[spouse.id])
  end

  it 'leaves alone a spouse whose customer already got tiers from their own row and does not report them' do
    spouse = tagged_customer('200', donor_tier_for_current_fiscal_year: 'Bronze')
    constituent('100', relationships: [spouse_link('100', '200')])

    result = call([donor('100')], seen_ids: Set[spouse.id])

    expect(tiers(spouse)).to eq([nil, 'Bronze'])
    expect(result.seen_ids).to be_empty
    expect(result.counts).to be_empty
  end

  it 'gives a spouse shared by two donors the tiers of the first donor in file order' do
    spouse = tagged_customer('200')
    constituent('100', relationships: [spouse_link('100', '200')])
    constituent('300', relationships: [spouse_link('300', '200')])

    result = call([donor('100', 'Gold', 'Gold'), donor('300', 'Bronze', 'Bronze')])

    expect(tiers(spouse)).to eq(%w[Gold Gold])
    expect(result.counts).to eq(spouse_updated: 1)
  end

  it 'returns a spouse with no customer as unplaced and creates no customer' do
    constituent('100', relationships: [spouse_link('100', '200')])
    constituent('200')

    result = nil
    expect { result = call([donor('100')]) }.not_to change(Address, :count)

    expect(result.unplaced_lgl_ids).to eq(%w[200])
    expect(result.seen_ids).to be_empty
    expect(result).not_to be_failed
  end

  describe 'what it ignores' do
    let!(:candidate) { tagged_customer('200') }

    def expect_ignored(result)
      expect(tiers(candidate)).to eq([nil, nil])
      expect(result.seen_ids).to be_empty
      expect(result.unplaced_lgl_ids).to eq([])
      expect(result.counts).to be_empty
      expect(result).not_to be_failed
    end

    it 'ignores a spouse that is only a name on the donor record' do
      constituent('100', spouse_name: 'Candice Example')

      expect_ignored(call([donor('100')]))
    end

    it 'ignores a relationship with another name' do
      constituent('100', relationships: [spouse_link('100', '200', name: 'Child')])

      expect_ignored(call([donor('100')]))
    end

    it 'ignores a spouse relationship without a related constituent id' do
      constituent('100', relationships: [spouse_link('100', '200').except('related_constituent_id')])

      expect_ignored(call([donor('100')]))
    end

    it 'ignores a spouse that is an organisation' do
      Address.find(candidate.id).address_tags.destroy_all
      constituent('100', relationships: [spouse_link('100', '200')])
      constituent('200', external: candidate.id.to_s, is_org: true)

      expect_ignored(call([donor('100')]))
    end

    it 'ignores a donor that is an organisation' do
      constituent('100', relationships: [spouse_link('100', '200')], is_org: true)

      expect_ignored(call([donor('100')]))
    end

    it 'ignores a spouse missing from the LGL listing' do
      Address.find(candidate.id).address_tags.destroy_all
      constituent('100', relationships: [spouse_link('100', '200')])

      expect_ignored(call([donor('100')]))
    end

    it 'ignores a donor missing from the LGL listing' do
      expect_ignored(call([donor('100')]))
    end
  end

  it 'matches the relationship name case-insensitively' do
    spouse = tagged_customer('200')
    constituent('100', relationships: [spouse_link('100', '200', name: ' spouse/PARTNER ')])

    call([donor('100')])

    expect(tiers(spouse)).to eq(%w[Gold Silver])
  end

  it "follows a relationship written from the spouse's side" do
    spouse = tagged_customer('200')
    constituent('100', relationships: [spouse_link('200', '100')])

    result = call([donor('100')])

    expect(tiers(spouse)).to eq(%w[Gold Silver])
    expect(result.seen_ids).to eq(Set[spouse.id])
  end

  it 'reads the LGL listing once however many donors there are, and a repeated LGL id applies once' do
    spouse = tagged_customer('200')
    other = tagged_customer('400')
    constituent('100', relationships: [spouse_link('100', '200')])
    constituent('300', relationships: [spouse_link('300', '400')])

    result = call([donor('100'), donor('300', 'Bronze', 'Bronze'), donor('100', 'Platinum', 'Platinum')])

    expect(client).to have_received(:constituents_with_relationships).once
    expect(tiers(spouse)).to eq(%w[Gold Silver])
    expect(tiers(other)).to eq(%w[Bronze Bronze])
    expect(result.counts).to eq(spouse_updated: 2)
  end

  it 'skips donors with no level and does not read LGL when none has one' do
    spouse = tagged_customer('200')
    constituent('100', relationships: [spouse_link('100', '200')])

    result = call([donor('100', nil, nil), donor('300', '', nil)])

    expect(client).not_to have_received(:constituents_with_relationships)
    expect(tiers(spouse)).to eq([nil, nil])
    expect(result.counts).to be_empty
    expect(result).not_to be_failed
  end

  it 'does nothing and does not fail when LGL is disabled' do
    allow(Lgl).to receive(:enabled?).and_return(false)
    constituent('100', relationships: [spouse_link('100', '200')])

    result = call([donor('100')])

    expect(result.counts).to be_empty
    expect(result.seen_ids).to be_empty
    expect(result.unplaced_lgl_ids).to eq([])
    expect(result).not_to be_failed
    expect(client).not_to have_received(:constituents_with_relationships)
  end

  it 'fails, applying nothing, when LGL raises while listing constituents' do
    allow(Rails.logger).to receive(:error)
    spouse = tagged_customer('200')
    constituent('100', relationships: [spouse_link('100', '200')])
    allow(client).to receive(:constituents_with_relationships).and_raise(Lgl::Error, 'rate limited')

    result = call([donor('100')])

    expect(result).to be_failed
    expect(tiers(spouse)).to eq([nil, nil])
    expect(result.seen_ids).to be_empty
    expect(result.counts).to be_empty
    expect(Rails.logger).to have_received(:error).with(/spouse donor levels stopped: Lgl::Error/)
  end

  it 'does not modify the seen ids passed in' do
    spouse = tagged_customer('200')
    constituent('100', relationships: [spouse_link('100', '200')])
    seen = Set[999_999]

    call([donor('100')], seen_ids: seen)

    expect(seen).to eq(Set[999_999])
    expect(seen).not_to include(spouse.id)
  end
end
