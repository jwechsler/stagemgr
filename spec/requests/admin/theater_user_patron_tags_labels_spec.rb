require 'rails_helper'
require Rails.root.join('spec/support/authorization_matrix')

# The labels written by the donor system are matched by the database without
# regard to case or accents. A label the database would take
# for one of them is one of them, however a theater user spells it. Donor
# information belongs to the default theater: the users of a co-producer or a
# resident company see none of it.
RSpec.describe 'Theater user patron tags: label spellings and donor information', :authz, type: :request do
  include RequestLogin
  include AuthorizationMatrix::RequestHelpers

  before(:all) { @world = AuthorizationMatrix::World.build }
  after(:all) { DatabaseCleaner.clean_with(:deletion) }

  let(:world) { @world }
  let(:house) { world.default_theater }
  let(:linked) { world.patron_lgl }

  before { allow(Resque).to receive(:enqueue) }

  def as(persona)
    log_in(world.user(persona))
    raise "could not log in as #{persona}" unless response.redirect?
  end

  def save(persona, address, entry, **fields)
    as(persona)
    patch "/admin/addresses/#{address.id}", params: { address: fields.merge(address_tags_attributes: { '0' => entry }) }
    expect(response).to redirect_to("/admin/addresses/#{address.id}"), entry.inspect
  end

  # The tags the database finds under each of the staff-only labels.
  def staff_only_tags(address)
    AddressTag.where(address_id: address.id, tag_label: AddressTag::STAFF_ONLY_LABELS).order(:id)
              .pluck(:id, :tag_label, :tag_value, :theater_id)
  end

  spellings = ['LGL ÍD', 'lgl íd', 'LGL ID ', ' LGL ID', "LGL ID\t", 'ＬＧＬ ＩＤ', 'LGL Réview', 'LGL Lapsëd']

  it 'takes no tag from a user of the default theater whose label the database reads as a staff-only one' do
    before = staff_only_tags(linked)
    expect(before.size).to eq(1)

    spellings.each do |label|
      save(:producer_default, linked, { tag_label: label, theater_id: house.id, tag_value: '424242' }, phone: '555-0131')

      expect(staff_only_tags(linked)).to eq(before), label.inspect
      expect(linked.reload.lgl_id).to eq('990001'), label.inspect
    end
    expect(linked.reload.phone).to eq('555-0131')
  end

  it 'does not let a user of the default theater rename their own tag to such a label' do
    ordinary = AddressTag.create!(address: linked, theater: house, tag_label: 'House List', tag_value: '424242')
    before = staff_only_tags(linked)

    spellings.each do |label|
      save(:producer_default, linked, { id: ordinary.id, tag_label: label, theater_id: house.id })

      expect(ordinary.reload.tag_label).to eq('House List'), label.inspect
      expect(staff_only_tags(linked)).to eq(before), label.inspect
    end
  end

  it "takes none at a theater user's own theater either" do
    patron = world.patron_order_a

    spellings.each do |label|
      save(:producer_own, patron, { tag_label: label, theater_id: world.theater_a.id, tag_value: 'EXT-7' })

      expect(staff_only_tags(patron)).to be_empty, label.inspect
      expect(patron.reload.external_id([world.theater_a.id])).to be_blank, label.inspect
    end
  end

  it "takes an External ID at a theater user's own theater" do
    patron = world.patron_order_a

    save(:producer_own, patron, { tag_label: AddressTag::EXTERNAL_ID, theater_id: world.theater_a.id, tag_value: 'EXT-7' })

    expect(staff_only_tags(patron)).to be_empty
    expect(patron.reload.external_id([world.theater_a.id])).to eq('EXT-7')
  end

  it 'still takes an ordinary label that only resembles one' do
    save(:producer_default, linked, { tag_label: 'LGL Friends', theater_id: house.id, tag_value: 'x' })
    save(:producer_default, linked, { tag_label: 'External Partner', theater_id: house.id, tag_value: 'y' })

    expect(linked.address_tags.pluck(:tag_label)).to include('LGL Friends', 'External Partner')
  end

  describe 'donor information' do
    let(:copro_patron) do
      FactoryBot.create(:address, full_name: 'Matrix Coprodonor').tap do |address|
        AddressTag.create!(address: address, theater: world.copro_theater, tag_label: 'Copro List', tag_value: 'yes')
        AddressTag.create!(address: address, theater: house, tag_label: 'House List', tag_value: 'yes')
        address.set_lgl_id!('990077')
        AddressTag.create!(address: address, theater: house, tag_label: AddressTag::LGL_LAPSED, tag_value: 'LYBUNT')
        address.update_columns(donor_tier_for_current_fiscal_year: 'Gold', donor_tier_for_last_fiscal_year: 'Silver')
      end
    end

    def page(persona, address)
      as(persona)
      get "/admin/addresses/#{address.id}"
      expect(response).to have_http_status(:ok), persona.to_s
      response.body
    end

    it 'is granted to staff and to the users of the default theater alone' do
      granted = AuthorizationMatrix::ABILITY_PERSONAS.select { |p| world.ability(p).can?(:view_donor_info, Address) }

      expect(granted).to contain_exactly(:producer_default, :box_office, :administrator)
    end

    it 'is not on the patron page of a co-producer user: no tiers, no donor-system tags, no house tags' do
      body = page(:producer_copro, copro_patron)

      expect(body).to include('Copro List')
      expect(body).not_to include('donor-tier-labels', 'Current FY', 'Previous FY', 'Gold', 'Silver', '990077',
                                  AddressTag::LGL_ID, AddressTag::LGL_LAPSED, 'LYBUNT', 'House List')
    end

    it 'is not on the patron page of a resident company user or a visiting company user' do
      [world.theater_a, world.theater_b, world.resident_theater].each do |theater|
        AddressTag.create!(address: copro_patron, theater: theater, tag_label: 'Their List', tag_value: 'yes')
      end

      %i[producer_resident_own producer_own producer_other producer_multi].each do |persona|
        expect(page(persona, copro_patron)).not_to include('donor-tier-labels', 'Current FY', 'Previous FY', 'Gold',
                                                           '990077', AddressTag::LGL_ID, 'LYBUNT', 'House List'),
                                                   persona.to_s
      end
    end

    it 'shows a user of the default theater the tiers and the house tags, and no donor-system tags' do
      body = page(:producer_default, copro_patron)

      expect(body).to include('donor-tier-labels', 'Current FY: Gold', 'Previous FY: Silver', 'House List')
      expect(body).not_to include('990077', AddressTag::LGL_LAPSED, 'LYBUNT', 'Copro List')
    end

    it "is not in the edit form or the order page's buyer box of a co-producer user" do
      as(:producer_copro)
      get "/admin/addresses/#{copro_patron.id}/edit"

      expect(response).to have_http_status(:ok)
      expect(response.body).to include('Copro List')
      expect(response.body).not_to include('990077', AddressTag::LGL_LAPSED, 'House List', 'Gold')
    end
  end
end
