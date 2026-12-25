require 'rails_helper'
require Rails.root.join('spec/support/authorization_matrix')

# A patron's tags belong to theaters. A theater user sees and edits the tags
# of their own theaters, the External ID among them; the labels written by
# the donor system are for staff. Donor tiers are shown to whoever may view
# donor information, and a patron's email is shown on the page to everyone
# who reaches the patron.
RSpec.describe 'Theater user patron tags and donor information', :authz, type: :request do
  include RequestLogin
  include AuthorizationMatrix::RequestHelpers

  before(:all) { @world = AuthorizationMatrix::World.build }
  after(:all) { DatabaseCleaner.clean_with(:deletion) }

  let(:world) { @world }
  let(:patron) { world.patron_order_a }

  before { allow(Resque).to receive(:enqueue) }

  def as(persona)
    log_in(world.user(persona))
    raise "could not log in as #{persona}" unless response.redirect?
  end

  def tag(address, theater, label, value = 'yes')
    AddressTag.create!(address: address, theater: theater, tag_label: label, tag_value: value)
  end

  def tag_state(*tags)
    tags.map { |t| AddressTag.find(t.id).attributes.except('updated_at') }
  end

  def edit_form(persona, address = patron)
    as(persona)
    get "/admin/addresses/#{address.id}/edit"
    expect(response).to have_http_status(:ok)
    Nokogiri::HTML(response.body)
  end

  # The tag entries of the edit form, as a browser would post them unchanged.
  def form_entries(form)
    fields = form.css('[name^="address[address_tags_attributes]"]')
    fields.each_with_object({}) do |field, entries|
      index, attribute = field['name'].scan(/\[(\w+)\]/).flatten.last(2)
      value = field.name == 'select' ? field.at_css('option[selected]')&.[]('value') || field.at_css('option')&.[]('value') : field['value']
      (entries[index] ||= {})[attribute] = value
    end
  end

  def save(persona, entries, address: patron, **fields)
    as(persona)
    patch "/admin/addresses/#{address.id}", params: { address: fields.merge(address_tags_attributes: entries) }
  end

  def saved?(address = patron)
    response.redirect? && response.location.end_with?("/admin/addresses/#{address.id}")
  end

  describe 'the edit form' do
    it "offers a theater user their own theaters' tags and no others" do
      own = tag(patron, world.theater_a, 'Own List')
      tag(patron, world.theater_b, 'Other List')
      AddressTag.create!(address: patron, theater: nil, tag_label: 'House List')
      external = tag(patron, world.theater_a, AddressTag::EXTERNAL_ID, 'EXT-1')
      tag(patron, world.theater_b, AddressTag::EXTERNAL_ID, 'EXT-2')

      entries = form_entries(edit_form(:producer_own))

      expect(entries.values.pluck('id')).to contain_exactly(own.id.to_s, external.id.to_s)
      expect(response.body).not_to include('Other List', 'House List', 'EXT-2')
    end

    it 'offers staff every tag' do
      tag(patron, world.theater_a, 'Own List')
      tag(patron, world.theater_b, 'Other List')
      tag(patron, world.theater_a, AddressTag::EXTERNAL_ID, 'EXT-1')

      AuthorizationMatrix::STAFF.each do |persona|
        expect(form_entries(edit_form(persona)).values.pluck('tag_label'))
          .to contain_exactly('Own List', 'Other List', AddressTag::EXTERNAL_ID), persona.to_s
      end
    end

    it "offers a theater user their own active theaters for a tag's theater" do
      tag(patron, world.theater_a, 'Own List')

      options = edit_form(:producer_multi).css('select[name$="[theater_id]"] option').pluck('value')

      expect(options).to match_array(world.ids(%i[theater_a theater_c]).map(&:to_s))
    end
  end

  describe 'saving as a theater user' do
    it 'changes, adds and removes tags of their own theaters' do
      kept = tag(patron, world.theater_a, 'Own List', 'old')
      removed = tag(patron, world.theater_a, 'Old List')

      save(:producer_own, { '0' => { id: kept.id, tag_label: 'Own List', theater_id: world.theater_a.id, tag_value: 'new' },
                            '1' => { id: removed.id, tag_label: 'Old List', theater_id: world.theater_a.id, _destroy: '1' },
                            '2' => { tag_label: 'Fresh List', theater_id: world.theater_a.id, tag_value: 'x' } })

      expect(saved?).to be(true)
      expect(kept.reload.tag_value).to eq('new')
      expect(AddressTag.exists?(removed.id)).to be(false)
      expect(patron.address_tags.where(tag_label: 'Fresh List', theater_id: world.theater_a.id).count).to eq(1)
    end

    it 'saves the form as the page posts it and leaves every tag as it was' do
      tags = [tag(patron, world.theater_a, 'Own List'), tag(patron, world.theater_b, 'Other List'),
              AddressTag.create!(address: patron, theater: nil, tag_label: 'House List'),
              tag(patron, world.theater_a, AddressTag::EXTERNAL_ID, 'EXT-1')]
      before = tag_state(*tags)

      save(:producer_own, form_entries(edit_form(:producer_own)), phone: '555-0101')

      expect(saved?).to be(true)
      expect(patron.reload.phone).to eq('555-0101')
      expect(tag_state(*tags)).to eq(before)
    end

    it "leaves another theater's tag untouched whatever the form says about it" do
      foreign = tag(patron, world.theater_b, 'Other List', 'theirs')
      houseless = AddressTag.create!(address: patron, theater: nil, tag_label: 'House List')
      before = tag_state(foreign, houseless)
      own_theater = world.theater_a.id

      [{ id: foreign.id, tag_label: 'Renamed', theater_id: world.theater_b.id },
       { id: foreign.id, tag_label: 'Other List', theater_id: own_theater },
       { id: foreign.id, tag_label: 'Other List', tag_value: 'mine' },
       { id: foreign.id, _destroy: '1' },
       { id: foreign.id, theater_id: own_theater, _destroy: '1' },
       { id: houseless.id, tag_label: 'House List', theater_id: own_theater },
       { id: houseless.id, _destroy: '1' }].each do |entry|
        save(:producer_own, { '0' => entry }, phone: '555-0102')

        expect(saved?).to be(true), entry.inspect
        expect(tag_state(foreign, houseless)).to eq(before), entry.inspect
      end
      expect(patron.reload.phone).to eq('555-0102')
    end

    it 'adds no tag at a theater that is not theirs' do
      count = AddressTag.count

      [{ tag_label: 'Planted', theater_id: world.theater_b.id },
       { tag_label: 'Planted', theater_id: '' },
       { tag_label: 'Planted' },
       { tag_label: 'Planted', theater_id: AuthorizationMatrix::MISSING_ID }].each do |entry|
        save(:producer_own, [entry])

        expect(saved?).to be(true), entry.inspect
      end
      expect(AddressTag.count).to eq(count)
    end

    it 'does not move their own tag to a theater that is not theirs' do
      own = tag(patron, world.theater_a, 'Own List')

      save(:producer_own, { '0' => { id: own.id, tag_label: 'Own List', theater_id: world.theater_b.id } })

      expect(saved?).to be(true)
      expect(own.reload.theater_id).to eq(world.theater_a.id)
    end

    it 'moves a tag between two of their own theaters' do
      own = tag(patron, world.theater_a, 'Own List')

      save(:producer_multi, { '0' => { id: own.id, tag_label: 'Own List', theater_id: world.theater_c.id } })

      expect(own.reload.theater_id).to eq(world.theater_c.id)
    end

    it "saves the rest of the form when an entry names another patron's tag" do
      elsewhere = tag(world.patron_order_b, world.theater_a, 'Elsewhere')
      before = tag_state(elsewhere)

      save(:producer_own, { '0' => { id: elsewhere.id, tag_label: 'Taken', theater_id: world.theater_a.id } },
           phone: '555-0103')

      expect(saved?).to be(true)
      expect(patron.reload.phone).to eq('555-0103')
      expect(tag_state(elsewhere)).to eq(before)
    end
  end

  describe 'the staff-only labels' do
    let(:linked) { world.patron_lgl }
    let(:house) { world.default_theater }
    let(:lgl_tag) { linked.address_tags.find_by!(tag_label: AddressTag::LGL_ID) }

    it 'are left off the patron page and the edit form of a user of the default theater' do
      tag(linked, house, AddressTag::LGL_REVIEW, 'Check the name')
      tag(linked, house, 'House List')

      expect(form_entries(edit_form(:producer_default, linked)).values.pluck('tag_label')).to eq(['House List'])
      get "/admin/addresses/#{linked.id}"
      expect(response.body).to include('House List')
      expect(response.body).not_to include(AddressTag::LGL_ID, AddressTag::LGL_REVIEW, lgl_tag.tag_value)
    end

    it 'are shown to staff on the patron page and the edit form' do
      AuthorizationMatrix::STAFF.each do |persona|
        expect(form_entries(edit_form(persona, linked)).values.pluck('tag_label')).to eq([AddressTag::LGL_ID])
        get "/admin/addresses/#{linked.id}"
        expect(response.body).to include(AddressTag::LGL_ID, lgl_tag.tag_value)
      end
    end

    it 'cannot be added, renamed, revalued or removed by a user of the default theater' do
      ordinary = tag(linked, house, 'House List')
      before = tag_state(lgl_tag, ordinary)
      count = AddressTag.count

      [{ id: lgl_tag.id, tag_label: AddressTag::LGL_ID, theater_id: house.id, tag_value: '1' },
       { id: lgl_tag.id, tag_label: 'Renamed', theater_id: house.id },
       { id: lgl_tag.id, _destroy: '1' },
       { id: ordinary.id, tag_label: 'lgl review', theater_id: house.id },
       *AddressTag::STAFF_ONLY_LABELS.map { |label| { tag_label: label, theater_id: house.id, tag_value: '77' } },
       { tag_label: 'LGL id', theater_id: house.id, tag_value: '77' }].each do |entry|
        save(:producer_default, { '0' => entry }, address: linked, phone: '555-0104')

        expect(saved?(linked)).to be(true), entry.inspect
        expect(tag_state(lgl_tag, ordinary)).to eq(before), entry.inspect
      end
      expect(AddressTag.count).to eq(count)
      expect(linked.reload.phone).to eq('555-0104')
    end

    it 'do not stop a user of the default theater saving their own tags on a linked patron' do
      save(:producer_default, { '0' => { tag_label: 'House List', theater_id: house.id, tag_value: 'x' } },
           address: linked)

      expect(saved?(linked)).to be(true)
      expect(linked.address_tags.pluck(:tag_label)).to contain_exactly(AddressTag::LGL_ID, 'House List')
    end

    it 'are edited by staff as before' do
      save(:box_office, { '0' => { id: lgl_tag.id, tag_label: AddressTag::LGL_ID, theater_id: house.id,
                                   tag_value: '990002' },
                          '1' => { tag_label: AddressTag::EXTERNAL_ID, theater_id: world.theater_b.id,
                                   tag_value: 'EXT-9' } }, address: linked)

      expect(saved?(linked)).to be(true)
      expect(lgl_tag.reload.tag_value).to eq('990002')
      expect(linked.address_tags.where(tag_label: AddressTag::EXTERNAL_ID, theater_id: world.theater_b.id)).to exist
    end

    it 'are not offered to a theater user typing a tag label' do
      tag(patron, world.theater_a, 'Lgl Friends')
      tag(patron, world.theater_a, AddressTag::LGL_REVIEW)
      tag(patron, world.theater_b, 'Lgl Others')

      as(:producer_own)
      get '/admin/addresses/autocomplete_tag', params: { term: 'L' }
      expect(response.parsed_body).to eq(['Lgl Friends'])

      as(:box_office)
      get '/admin/addresses/autocomplete_tag', params: { term: 'L' }
      expect(response.parsed_body).to include('Lgl Friends', 'Lgl Others', AddressTag::LGL_REVIEW, AddressTag::LGL_ID)
    end
  end

  describe 'the External ID' do
    let(:own_theater) { world.theater_a }
    let(:other_theater) { world.theater_b }

    def external_id_at(theater)
      patron.reload.external_id([theater.id])
    end

    it "is shown to a theater user for their own theater, on the patron page and the edit form" do
      own = tag(patron, own_theater, AddressTag::EXTERNAL_ID, 'EXT-OWN-1')
      tag(patron, other_theater, AddressTag::EXTERNAL_ID, 'EXT-OTHER-1')

      entries = form_entries(edit_form(:producer_own)).values
      expect(entries.pluck('id')).to eq([own.id.to_s])
      expect(entries.pluck('tag_label', 'tag_value')).to eq([[AddressTag::EXTERNAL_ID, 'EXT-OWN-1']])
      expect(response.body).not_to include('EXT-OTHER-1')

      get "/admin/addresses/#{patron.id}"
      expect(response.body).to include(AddressTag::EXTERNAL_ID, 'EXT-OWN-1')
      expect(response.body).not_to include('EXT-OTHER-1')
    end

    it "is shown to a user of several theaters for each of them and for no other" do
      tag(patron, world.theater_a, AddressTag::EXTERNAL_ID, 'EXT-A-1')
      tag(patron, world.theater_c, AddressTag::EXTERNAL_ID, 'EXT-C-1')
      tag(patron, world.theater_b, AddressTag::EXTERNAL_ID, 'EXT-B-1')

      values = form_entries(edit_form(:producer_multi)).values.pluck('tag_value')

      expect(values).to contain_exactly('EXT-A-1', 'EXT-C-1')
    end

    it 'is added, changed and removed by a theater user at their own theater' do
      save(:producer_own, [{ tag_label: AddressTag::EXTERNAL_ID, theater_id: own_theater.id, tag_value: 'EXT-NEW' }])
      expect(saved?).to be(true)
      expect(external_id_at(own_theater)).to eq('EXT-NEW')

      own = patron.address_tags.find_by!(tag_label: AddressTag::EXTERNAL_ID, theater_id: own_theater.id)
      save(:producer_own, { '0' => { id: own.id, tag_label: AddressTag::EXTERNAL_ID, theater_id: own_theater.id,
                                     tag_value: 'EXT-CHANGED' } })
      expect(external_id_at(own_theater)).to eq('EXT-CHANGED')

      save(:producer_own, { '0' => { id: own.id, _destroy: '1' } })
      expect(saved?).to be(true)
      expect(AddressTag.exists?(own.id)).to be(false)
    end

    it "stays as it is at another theater, whatever a theater user's form says about it" do
      foreign = tag(patron, other_theater, AddressTag::EXTERNAL_ID, 'EXT-OTHER-1')
      before = tag_state(foreign)
      count = AddressTag.count

      [{ id: foreign.id, tag_label: AddressTag::EXTERNAL_ID, theater_id: other_theater.id, tag_value: 'EXT-MINE' },
       { id: foreign.id, tag_label: AddressTag::EXTERNAL_ID, theater_id: own_theater.id },
       { id: foreign.id, tag_label: AddressTag::EXTERNAL_ID, tag_value: 'EXT-MINE' },
       { id: foreign.id, _destroy: '1' },
       { tag_label: AddressTag::EXTERNAL_ID, theater_id: other_theater.id, tag_value: 'EXT-MINE' },
       { tag_label: AddressTag::EXTERNAL_ID, tag_value: 'EXT-MINE' }].each do |entry|
        save(:producer_own, { '0' => entry }, phone: '555-0107')

        expect(saved?).to be(true), entry.inspect
        expect(tag_state(foreign)).to eq(before), entry.inspect
      end
      expect(AddressTag.count).to eq(count)
      expect(patron.reload.phone).to eq('555-0107')
    end

    it "stays at the theater user's own theater when their form names another theater for it" do
      own = tag(patron, own_theater, AddressTag::EXTERNAL_ID, 'EXT-OWN-1')
      before = tag_state(own)

      [{ id: own.id, tag_label: AddressTag::EXTERNAL_ID, theater_id: other_theater.id, tag_value: 'EXT-MOVED' },
       { id: own.id, tag_label: AddressTag::LGL_ID, theater_id: own_theater.id, tag_value: 'EXT-OWN-1' }].each do |entry|
        save(:producer_own, { '0' => entry })

        expect(saved?).to be(true), entry.inspect
        expect(tag_state(own)).to eq(before), entry.inspect
      end
    end

    it 'is offered to a theater user typing a tag label once it is in use at their theater' do
      tag(patron, other_theater, AddressTag::EXTERNAL_ID, 'EXT-OTHER-1')

      as(:producer_own)
      get '/admin/addresses/autocomplete_tag', params: { term: 'Ext' }
      expect(response.parsed_body).to eq([])

      tag(patron, own_theater, AddressTag::EXTERNAL_ID, 'EXT-OWN-1')
      get '/admin/addresses/autocomplete_tag', params: { term: 'Ext' }
      expect(response.parsed_body).to eq([AddressTag::EXTERNAL_ID])
    end

    it 'is shown to staff and edited by them for every theater' do
      tag(patron, own_theater, AddressTag::EXTERNAL_ID, 'EXT-OWN-1')
      foreign = tag(patron, other_theater, AddressTag::EXTERNAL_ID, 'EXT-OTHER-1')

      expect(form_entries(edit_form(:box_office)).values.pluck('tag_value')).to contain_exactly('EXT-OWN-1',
                                                                                                'EXT-OTHER-1')
      save(:box_office, { '0' => { id: foreign.id, tag_label: AddressTag::EXTERNAL_ID,
                                   theater_id: other_theater.id, tag_value: 'EXT-STAFF' } })
      expect(external_id_at(other_theater)).to eq('EXT-STAFF')
    end
  end

  describe "a tag at a theater that is no longer active" do
    def selected_theater(form, tag)
      index = form_entries(form).find { |_, entry| entry['id'] == tag.id.to_s }&.first
      form.at_css(%(select[name="address[address_tags_attributes][#{index}][theater_id]"] option[selected]))&.[]('value')
    end

    it 'keeps its theater when a theater user saves the form' do
      own = tag(patron, world.theater_c, 'Old Company List')
      world.theater_c.update_columns(status: Theater::INACTIVE)

      form = edit_form(:producer_multi)
      expect(selected_theater(form, own)).to eq(world.theater_c.id.to_s)
      save(:producer_multi, form_entries(form), phone: '555-0105')

      expect(saved?).to be(true)
      expect(own.reload.theater_id).to eq(world.theater_c.id)
    ensure
      world.theater_c.update_columns(status: Theater::ACTIVE)
    end

    it 'keeps its theater when staff save the form' do
      old = tag(patron, world.theater_b, 'Old Company List')
      current = tag(patron, world.theater_a, 'Own List')
      world.theater_b.update_columns(status: Theater::INACTIVE)

      AuthorizationMatrix::STAFF.each do |persona|
        form = edit_form(persona)
        expect(selected_theater(form, old)).to eq(world.theater_b.id.to_s), persona.to_s
        # The inactive theater is offered for its own tag only.
        expect(form.css('select[name$="[theater_id]"] option').pluck('value').count(world.theater_b.id.to_s)).to eq(1)
        save(persona, form_entries(form), phone: '555-0106')

        expect(saved?).to be(true), persona.to_s
        expect([old.reload.theater_id, current.reload.theater_id]).to eq([world.theater_b.id, world.theater_a.id])
      end
    ensure
      world.theater_b.update_columns(status: Theater::ACTIVE)
    end
  end

  describe 'saving a patron under the name and email of an older record' do
    let(:older) { world.patron_order_default }

    before { older.update_columns(email: 'matrix.older@example.com', phone: '555-0177') }

    def save_as_older(persona)
      as(persona)
      patch "/admin/addresses/#{patron.id}",
            params: { address: { full_name: older.full_name, email: 'matrix.older@example.com', line1: '', line2: '',
                                 city: '', state: '', zipcode: '', phone: '' } }
    end

    it 'merges the two for a theater user, and no blank field replaces a value on file' do
      before = older.reload.attributes.slice('email', 'first_name', 'last_name', 'full_name', 'line1', 'city',
                                             'state', 'zipcode', 'phone')
      expect(before.values).to all(be_present)

      save_as_older(:producer_own)

      expect(saved?(older)).to be(true)
      expect(Address.exists?(patron.id)).to be(false)
      expect(older.reload.attributes.slice(*before.keys)).to eq(before)
      expect(world.ticket_order_a.reload.address_id).to eq(older.id)
    end

    it "leaves the older record's donor-system review for staff when a theater user merges" do
      review = tag(older, world.default_theater, AddressTag::LGL_REVIEW, 'Check the name')

      save_as_older(:producer_own)

      expect(Address.exists?(patron.id)).to be(false)
      expect(AddressTag.exists?(review.id)).to be(true)
    end

    it 'settles the review when staff merge, as before' do
      review = tag(older, world.default_theater, AddressTag::LGL_REVIEW, 'Check the name')

      save_as_older(:box_office)

      expect(Address.exists?(patron.id)).to be(false)
      expect(AddressTag.exists?(review.id)).to be(false)
    end
  end

  describe 'donor tiers on the patron page' do
    def page(persona, address)
      as(persona)
      get "/admin/addresses/#{address.id}"
      expect(response).to have_http_status(:ok)
      response.body
    end

    before do
      [patron, world.patron_lgl].each do |address|
        address.update_columns(donor_tier_for_current_fiscal_year: 'Gold', donor_tier_for_last_fiscal_year: 'Silver')
      end
    end

    it 'are shown to staff and to a user of the default theater' do
      expect(page(:producer_default, world.patron_lgl)).to include('donor-tier-labels', 'Current FY: Gold')
      AuthorizationMatrix::STAFF.each do |persona|
        expect(page(persona, patron)).to include('donor-tier-labels', 'Current FY: Gold', 'Previous FY: Silver')
      end
    end

    it 'are not shown to other theater users, resident or not' do
      %i[producer_own producer_resident_own producer_multi].each do |persona|
        expect(page(persona, patron)).not_to include('donor-tier-labels', 'Current FY', 'Previous FY', 'Gold'), persona.to_s
      end
    end
  end

  describe 'email on the patron page' do
    it 'is the address itself for every user who reaches the patron' do
      patron.update_columns(email: 'matrix.ticketa@example.com')

      %i[producer_own producer_resident_own box_office].each do |persona|
        as(persona)
        get "/admin/addresses/#{patron.id}"

        link = Nokogiri::HTML(response.body).at_css('a[href="mailto:matrix.ticketa@example.com"]')
        expect(link&.text).to eq('matrix.ticketa@example.com'), persona.to_s
        expect(response.body).not_to include('[send e-mail]')
      end
    end
  end
end
