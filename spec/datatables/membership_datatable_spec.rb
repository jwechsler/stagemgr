require 'rails_helper'

# The admin Memberships list (Admin > Memberships). Sorting by status, start
# and duration uses custom SQL that has to agree with the Ruby rules the rows
# display; searching, the status filter and permission scoping are the
# datatable's own.
RSpec.describe MembershipDatatable do
  include ActiveSupport::Testing::TimeHelpers

  # The index page's columns, in its order.
  def self.column_names
    %w[member_code offer member status start membership_end duration actions]
  end

  let(:admin) { FactoryBot.create(:admin_user) }
  let(:box_office) { FactoryBot.create(:user, is_box_office_user: true) }
  let(:theater_user) { FactoryBot.create(:user) }

  # +sorts+ is an ordered list of [column, direction] pairs, as DataTables
  # sends a multi-column sort.
  def params(sorts: [%w[status asc], %w[member asc]], start: 0, length: 100, status: nil, search: '')
    columns = self.class.column_names.each_with_index.to_h do |name, index|
      [index.to_s, { data: name, name: '', searchable: %w[duration actions].exclude?(name).to_s,
                     orderable: (name != 'actions').to_s, search: { value: '', regex: 'false' } }]
    end
    order = sorts.each_with_index.to_h do |(column, direction), index|
      [index.to_s, { column: self.class.column_names.index(column).to_s, dir: direction }]
    end
    hash = { draw: '1', start: start.to_s, length: length.to_s, columns: columns, order: order,
             search: { value: search, regex: 'false' } }
    hash[:status] = status unless status.nil?
    ActionController::Parameters.new(hash)
  end

  # Returns the JSON and every SQL statement the draw ran. The decorator's
  # Edit link asks the view context's current_user, so that is +user+ too.
  def draw(user: admin, **options)
    allow(Draper::ViewContext.current).to receive(:current_user).and_return(user)
    datatable = described_class.new(params(**options), current_user: user)
    statements = []
    callback = lambda do |_name, _start, _finish, _id, payload|
      statements << payload[:sql] unless %w[SCHEMA CACHE].include?(payload[:name])
    end
    json = ActiveSupport::Notifications.subscribed(callback, 'sql.active_record') { datatable.as_json }
    [json, statements]
  end

  def ids(user: admin, **options)
    json, = draw(user: user, **options)
    expect(json).not_to have_key(:error)
    json[:data].map { |row| row[:DT_RowId].to_i }
  end

  def membership(**attributes)
    FactoryBot.create(:membership, **attributes)
  end

  def address(full_name)
    FactoryBot.create(:address, full_name: full_name)
  end

  describe 'sorting by duration' do
    # 2026-03-10, after the switch to daylight time.
    let(:today) { Time.zone.local(2026, 3, 10, 12) }

    # Every branch of Membership#duration_months, plus a tie on 2 and a
    # second NULL so the memberships.id tiebreak decides some places. The
    # NULL durations (no end date) sort first ascending and last descending:
    # MySQL puts NULL lowest.
    let!(:records) do
      travel_to(today) do
        {
          # Active, member_since only: Dec 5 - Mar 10 today is 3 months + a partial = 4
          active_since: membership(member_since: Date.new(2025, 12, 5)),
          # Active, start_date wins over member_since: Oct 20 - Mar 10 is 5 (no partial)
          active_start: membership(start_date: Date.new(2025, 10, 20), member_since: Date.new(2020, 1, 1)),
          # Jan 15 - Feb 8 is 1
          short_partial: membership(status: Membership::CANCELED, start_date: Date.new(2026, 1, 15),
                                    ended_at: Date.new(2026, 2, 8)),
          # Jan 15 - Feb 20 is 2
          long_partial: membership(status: Membership::EXPIRED, member_since: Date.new(2026, 1, 15),
                                   ended_at: Date.new(2026, 2, 20)),
          # End before start is 0
          backwards: membership(status: Membership::CANCELED, start_date: Date.new(2026, 2, 1),
                                ended_at: Date.new(2026, 1, 1)),
          # No end date: nil
          pending: membership(status: Membership::PENDING, member_since: Date.new(2026, 1, 1)),
          # Jan 1 2024 - Jun 30 2025 is 17 + a partial = 18
          suspended: membership(status: Membership::SUSPENDED, member_since: Date.new(2024, 1, 1),
                                ended_at: Date.new(2025, 6, 30)),
          # Jan 1 - Feb 10 is 1 + a partial = 2, tying long_partial
          tied: membership(status: Membership::EXPIRED, member_since: Date.new(2026, 1, 1),
                           ended_at: Date.new(2026, 2, 10)),
          # A second NULL
          pending_too: membership(status: Membership::PENDING, member_since: Date.new(2025, 6, 1))
        }
      end
    end

    it 'covers every branch of duration_months' do
      travel_to(today) do
        durations = records.transform_values(&:duration_months)
        expect(durations).to eq(active_since: 4, active_start: 5, short_partial: 1, long_partial: 2,
                                backwards: 0, pending: nil, suspended: 18, tied: 2, pending_too: nil)
      end
    end

    it 'orders ascending as duration_months does, NULL first' do
      travel_to(today) do
        expected = records.values.sort_by { |m| [m.duration_months || -1, m.id] }.map(&:id)
        sorted = ids(sorts: [%w[duration asc]])
        expect(sorted).to eq(expected)
        expect(sorted.first(2)).to eq([records[:pending].id, records[:pending_too].id])
      end
    end

    it 'orders descending as duration_months does, NULL last' do
      travel_to(today) do
        expected = records.values.sort_by { |m| [-(m.duration_months || -1), -m.id] }.map(&:id)
        sorted = ids(sorts: [%w[duration desc]])
        expect(sorted).to eq(expected)
        expect(sorted.last(2)).to eq([records[:pending_too].id, records[:pending].id])
      end
    end

    it 'shows the same duration it sorts by' do
      travel_to(today) do
        json, = draw(sorts: [%w[duration asc]])
        shown = json[:data].to_h { |row| [row[:DT_RowId].to_i, row[:duration]] }
        expect(shown).to eq(records.values.to_h { |m| [m.id, m.duration_months.to_s] })
      end
    end
  end

  describe 'duration on a day the app zone and UTC disagree' do
    # 03:00 UTC on Mar 11 is 22:00 Central on Mar 10.
    let(:late_evening) { Time.utc(2026, 3, 11, 3) }
    # Created first, so it wins the id tiebreak if the Active row also
    # counted 2: Jan 1 - Feb 15 is 1 + a partial = 2.
    let!(:closed) do
      membership(status: Membership::EXPIRED, member_since: Date.new(2026, 1, 1), ended_at: Date.new(2026, 2, 15))
    end
    let!(:active) { travel_to(late_evening) { membership(member_since: Date.new(2026, 2, 10)) } }

    it "counts an Active membership to the app zone's today" do
      travel_to(late_evening) do
        expect(Date.current).to eq(Date.new(2026, 3, 10))
        expect(Time.current.utc.to_date).to eq(Date.new(2026, 3, 11))

        json, statements = draw(sorts: [%w[duration asc]])
        page_query = statements.find { |sql| sql.include?('GREATEST(0') }

        # Feb 10 - Mar 10 is 1; counted to Mar 11 it would be 2.
        expect(json[:data].map { |row| [row[:DT_RowId].to_i, row[:duration]] })
          .to eq([[active.id, '1'], [closed.id, '2']])
        expect(page_query).to include("'2026-03-10'")
        expect(page_query).not_to include("'2026-03-11'")
      end
    end
  end

  describe 'sorting by status' do
    let!(:by_status) do
      # Created in reverse priority so id order cannot pass for priority order.
      MembershipDatatable::STATUS_PRIORITY.reverse.index_with do |status|
        membership(status: status, ended_at: Date.current)
      end
    end

    it 'puts statuses in business priority ascending, not alphabetically' do
      expected = MembershipDatatable::STATUS_PRIORITY.map { |status| by_status[status].id }
      expect(MembershipDatatable::STATUS_PRIORITY).not_to eq(MembershipDatatable::STATUS_PRIORITY.sort)
      expect(ids(sorts: [%w[status asc]])).to eq(expected)
    end

    it 'reverses the priority descending' do
      expected = MembershipDatatable::STATUS_PRIORITY.reverse.map { |status| by_status[status].id }
      expect(ids(sorts: [%w[status desc]])).to eq(expected)
    end
  end

  describe 'sorting by member' do
    # Full-name order would be Adam Zimmer, Al Aaronson, Bea Aaronson, Zoe
    # Aaron; last-then-first order puts Aaron before its prefix-extension
    # Aaronson and orders the Aaronsons by first name.
    let!(:zimmer) { membership(address: address('Adam Zimmer')) }
    let!(:bea) { membership(address: address('Bea Aaronson')) }
    let!(:aaron) { membership(address: address('Zoe Aaron')) }
    let!(:al) { membership(address: address('Al Aaronson')) }

    it 'has the names the examples rely on' do
      expect([aaron, al, bea, zimmer].map { |m| [m.address.first_name, m.address.last_name] })
        .to eq([%w[Zoe Aaron], %w[Al Aaronson], %w[Bea Aaronson], %w[Adam Zimmer]])
    end

    it 'sorts by last name, then first name' do
      expect(ids(sorts: [%w[member asc]])).to eq([aaron, al, bea, zimmer].map(&:id))
    end

    it 'reverses exactly descending' do
      expect(ids(sorts: [%w[member desc]])).to eq([zimmer, bea, al, aaron].map(&:id))
    end

    it 'still shows and searches the full name' do
      json, = draw(sorts: [%w[member asc]], search: 'Zoe')
      expect(json[:data].pluck(:member)).to eq(['Zoe Aaron'])
    end
  end

  describe 'paging' do
    let(:offer) { FactoryBot.create(:membership_offer) }
    let(:patron) { address('Pat Same') }
    let(:since) { Date.new(2025, 5, 1) }

    # Fourteen Active memberships on one offer and one start date: status,
    # start and duration tie throughout, and the member sort ties within each
    # name (three identically named addresses, one patron holding three).
    let!(:memberships) do
      names = ['Pat Same', 'Pat Same', 'Pat Same', 'Lee Same', 'Lee Same', 'Ann Other', 'Ann Other', 'Bo Third']
      on_names = names.map { |name| membership(membership_offer: offer, member_since: since, address: address(name)) }
      own = Array.new(3) { membership(membership_offer: offer, member_since: since, address: patron) }
      singles = Array.new(3) { membership(membership_offer: offer, member_since: since) }
      on_names + own + singles
    end
    let(:patron_ids) { memberships.select { |m| m.address_id == patron.id }.map(&:id) }

    sorts = {
      'the default status then member' => [%w[status asc], %w[member asc]],
      'status ascending' => [%w[status asc]],
      'status descending' => [%w[status desc]],
      'duration ascending' => [%w[duration asc]],
      'duration descending' => [%w[duration desc]],
      'member ascending' => [%w[member asc]],
      'member descending' => [%w[member desc]]
    }

    sorts.each do |label, sort|
      it "pages #{label} with no row repeated or dropped, ending on memberships.id" do
        full = ids(sorts: sort)
        expect(full).to match_array(memberships.map(&:id))

        pages = []
        page_queries = []
        (0...full.size).step(3) do |start|
          json, statements = draw(sorts: sort, start: start, length: 3)
          pages.concat(json[:data].map { |row| row[:DT_RowId].to_i })
          page_queries << statements.grep(/ORDER BY/).last
        end

        expect(pages).to eq(full)
        direction = sort.first.last.upcase
        page_queries.each do |sql|
          expect(sql).to match(/ORDER BY .*memberships\.id #{direction}\s+LIMIT 3/), "page query:\n#{sql}"
        end
      end
    end

    it "keeps a patron's own memberships in id order in the sort's direction" do
      asc = ids(sorts: [%w[member asc]])
      desc = ids(sorts: [%w[member desc]])
      expect(asc.select { |id| patron_ids.include?(id) }).to eq(patron_ids.sort)
      expect(desc.select { |id| patron_ids.include?(id) }).to eq(patron_ids.sort.reverse)
    end
  end

  describe 'row ids' do
    let!(:memberships) { FactoryBot.create_list(:membership, 2) }

    it 'sets DT_RowId to the membership id' do
      json, = draw
      expect(json[:data].pluck(:DT_RowId)).to match_array(memberships.map { |m| m.id.to_s })
      json[:data].each { |row| expect(row).not_to have_key(:DT_RowID) }
    end
  end

  describe 'sorting by start' do
    # Dates alternate between start_date and member_since, and each
    # start_date row has a member_since that would sort it elsewhere.
    let!(:march) { membership(start_date: Date.new(2025, 3, 1), member_since: Date.new(2019, 1, 1)) }
    let!(:january) { membership(start_date: nil, member_since: Date.new(2025, 1, 1)) }
    let!(:april) { membership(start_date: nil, member_since: Date.new(2025, 4, 1)) }
    let!(:february) { membership(start_date: Date.new(2025, 2, 1), member_since: Date.new(2026, 1, 1)) }

    it 'sorts by start_date, falling back to member_since' do
      expect(ids(sorts: [%w[start asc]])).to eq([january, february, march, april].map(&:id))
      expect(ids(sorts: [%w[start desc]])).to eq([april, march, february, january].map(&:id))
    end
  end

  describe 'status filter' do
    let!(:by_status) do
      Membership::RECURRING_STATUSES.index_with { |status| membership(status: status) }
    end

    it 'offers on the page exactly the statuses the filter knows' do
      expect(MembershipDatatable::STATUS_PRIORITY).to match_array(Membership::RECURRING_STATUSES)
    end

    Membership::RECURRING_STATUSES.each do |status|
      it "returns only #{status} rows for #{status}" do
        expect(ids(status: status)).to eq([by_status[status].id])
      end
    end

    it 'returns every row for a blank status' do
      expect(ids(status: '')).to match_array(by_status.values.map(&:id))
    end

    it 'returns every row for an unknown status' do
      expect(ids(status: 'Bogus')).to match_array(by_status.values.map(&:id))
    end
  end

  describe 'permission scoping' do
    let!(:memberships) { FactoryBot.create_list(:membership, 2) }
    let(:theater) { FactoryBot.create(:theater) }

    it 'shows an administrator every membership' do
      expect(ids(user: admin)).to match_array(memberships.map(&:id))
    end

    it 'shows a box office user every membership' do
      expect(ids(user: box_office)).to match_array(memberships.map(&:id))
    end

    it 'shows a theater user none' do
      theater_user.theaters << theater
      json, = draw(user: theater_user)
      expect(json[:data]).to be_empty
      expect(json[:recordsTotal]).to eq(0)
    end
  end

  describe 'searching' do
    let(:offer) { FactoryBot.create(:membership_offer, name: 'Gold Circle') }
    let!(:coded) { membership(member_code: 'QZX-123', address: address('Carla Brandt')) }
    let!(:named) { membership(address: address('Philippa Mendoza')) }
    let!(:offered) { membership(membership_offer: offer, address: address('Otto Lind')) }

    it 'matches member_code from the start only' do
      expect(ids(search: 'QZX')).to eq([coded.id])
      expect(ids(search: 'ZX-1')).to be_empty
    end

    it 'matches the member by full name or last name from the start' do
      expect(ids(search: 'Philippa')).to eq([named.id])
      expect(ids(search: 'Mendoza')).to eq([named.id])
      expect(ids(search: 'endoza')).to be_empty
    end

    it 'matches the offer name anywhere' do
      expect(ids(search: 'Circle')).to eq([offered.id])
    end
  end

  describe 'row contents' do
    let(:offer) { FactoryBot.create(:membership_offer, name: 'Silver & Gold') }
    let!(:member) do
      membership(member_code: 'TW-ROW123', membership_offer: offer, address: address('Rhea Castellan'),
                 status: Membership::CANCELED, start_date: Date.new(2025, 1, 15), ended_at: Date.new(2025, 7, 20))
    end

    def row(user: admin)
      json, = draw(user: user)
      json[:data].find { |r| r[:DT_RowId] == member.id.to_s }
    end

    it 'fills every cell' do
      cells = row

      expect(cells[:member_code]).to include('TW-ROW123').and include(%(href="/admin/memberships/#{member.id}"))
      expect(cells[:offer]).to include('Silver &amp; Gold').and include('Production')
      expect(cells[:member]).to eq('Rhea Castellan')
      expect(cells[:status]).to eq(Membership::CANCELED)
      expect(cells[:start]).to eq('01/15/2025')
      expect(cells[:membership_end]).to eq('07/20/2025')
      expect(cells[:duration]).to eq('7')
      expect(cells[:actions]).to include('Edit').and include("/admin/memberships/#{member.id}/edit")
    end

    it 'shows a one-time membership its expiry' do
      member.update_columns(ended_at: nil, expires_on: Date.new(2026, 5, 31))
      expect(row[:membership_end]).to include('05/31/2026').and include('Expires')
    end

    it 'shows an Active membership cancelling at period end its last billing date' do
      member.update_columns(status: Membership::ACTIVE, ended_at: nil, cancel_at_period_end: true,
                            next_billing_date: Date.new(2026, 4, 2))
      expect(row[:membership_end]).to include('04/02/2026').and include('Cancel pending')
    end

    it 'leaves out the Edit link for a user who cannot update the membership' do
      allow(box_office).to receive(:can?).and_call_original
      allow(box_office).to receive(:can?).with(:update, anything).and_return(false)
      expect(row(user: box_office)[:actions]).not_to include('Edit')
    end
  end

  describe 'every sortable column' do
    before do
      membership(status: Membership::PENDING, address: address('Ann Bell'))
      membership(status: Membership::CANCELED, ended_at: Date.current, address: address('Cy Dorn'))
      membership(start_date: Date.current - 40, address: address('Eve Fry'))
    end

    it 'runs with ONLY_FULL_GROUP_BY in force' do
      mode = Membership.connection.select_value('SELECT @@SESSION.sql_mode')
      expect(mode).to include('ONLY_FULL_GROUP_BY')
    end

    (column_names - %w[actions]).product(%w[asc desc]).each do |column, direction|
      it "sorts by #{column} #{direction} without an error" do
        json, = draw(sorts: [[column, direction]])
        expect(json).not_to have_key(:error)
        expect(json[:data].size).to eq(3)
      end
    end
  end
end
