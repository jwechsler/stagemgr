require 'rails_helper'
require Rails.root.join('spec/support/hostile_text')

# Production: 250k orders, each COUNT(DISTINCT orders.id) over the eager-load joins examines ~1M rows in 3.4-4.3 s, twice per draw.
# The datatable's total and filtered counts must not eager-load: no seats join ever, other joins only when a filter needs them.
RSpec.describe OrdersDatatable do
  let(:admin) { FactoryBot.create(:admin_user) }
  let(:column_names) { %w[id code name seats status visits total description order_id] }

  # Two seats on one order so a naive join would multiply its rows.
  let!(:seated) do
    FactoryBot.create(:ticket_order, :for_a_pair_of_tickets, :reserved_seating,
                      address: FactoryBot.create(:address, last_name: 'Quillfeather', full_name: 'Ada Quillfeather'))
  end
  let!(:general) { FactoryBot.create(:ticket_order, :for_a_single_ticket) }
  # No performance, so an INNER join on performances would drop it.
  let!(:bare) { FactoryBot.create(:donation_order) }

  # page[:then_by]: further [column, direction] sorts after the first, as a
  # shift-click multi-column sort sends them.
  def params(searches = {}, order_column = '0', direction = 'desc', page = {})
    columns = column_names.each_with_index.to_h do |name, index|
      [index.to_s, { data: name, name: '', searchable: (index < 5).to_s, orderable: 'true',
                     search: { value: searches.fetch(name, ''), regex: 'false' } }]
    end
    sorts = [[order_column, direction], *page.fetch(:then_by, [])].each_with_index.to_h do |(column, dir), index|
      [index.to_s, { column: column, dir: dir }]
    end
    ActionController::Parameters.new(draw: '1', start: page.fetch(:start, 0).to_s,
                                     length: page.fetch(:length, 25).to_s, columns: columns,
                                     order: sorts, search: { value: '', regex: 'false' })
  end

  def draw(searches = {}, order_column = '0', direction = 'desc', page = {})
    datatable = described_class.new(params(searches, order_column, direction, page), current_user: admin)
    statements = []
    callback = lambda do |_name, _start, _finish, _id, payload|
      next if %w[SCHEMA CACHE].include?(payload[:name])

      statements << payload[:sql]
    end
    json = ActiveSupport::Notifications.subscribed(callback, 'sql.active_record') { datatable.as_json }
    [json, statements.grep(/SELECT COUNT/i), statements]
  end

  it 'has the fixtures the examples rely on' do
    expect(seated.seats.count).to be >= 2
    expect(bare.reload).to have_attributes(performance_id: nil)
    expect(bare.address_id).to be_present
  end

  it 'marks a digital ticket order with the icon in its first column only' do
    venue = general.performance.production.venue
    FactoryBot.create(:visit_block, :digital_ticket, location: venue.location, venues: [venue])
    general.update!(digital_ticket: true)

    rows = draw.first[:data].index_by { |row| row[:order_id] }

    expect(rows[general.id.to_s][:id]).to include('digital-order-icon')
    expect(rows[seated.id.to_s][:id]).not_to include('digital-order-icon')
  end

  describe 'patron-typed text in the cells' do
    include HostileText

    def cells_for(text)
      general.address.update_columns(first_name: text, last_name: text, full_name: text)
      general.update_columns(hold_under: "x#{text}", special_request: text, notes: text, marketing_source: text)
      draw.first[:data].find { |row| row[:order_id] == general.id.to_s }
    end

    it 'sends a hostile name and hold-under name as text, and no live tag in any cell' do
      cells = cells_for(HostileText::HOSTILE)

      expect_inert(cells[:name], times: 2)
      cells.each_value { |cell| expect(Nokogiri::HTML.fragment(cell.to_s).css('script, img')).to be_empty }
    end

    it 'sends ordinary punctuation escaped once' do
      expect_escaped_once(cells_for(HostileText::ORDINARY)[:name], times: 2)
    end
  end

  it 'counts every order once with no search term' do
    json, = draw

    expect(json[:recordsTotal]).to eq(3)
    expect(json[:recordsFiltered]).to eq(3)
    expect(json[:data].size).to eq(3)
    expect(json[:data].pluck(:order_id)).to match_array([seated.id, general.id, bare.id].map(&:to_s))
  end

  it 'counts an unfiltered draw on orders alone' do
    json, counts = draw

    expect(json[:recordsTotal]).to eq(3)
    expect(counts).not_to be_empty
    counts.each do |sql|
      expect(sql).not_to match(/seat_assignments|\bseats\b|addresses|performances|productions|subquery_for_count/),
                         "count statement joins more than orders:\n#{sql}"
    end
  end

  it 'counts a name-filtered draw without the seats join' do
    json, counts = draw('name' => 'Quillfeather')

    expect(json[:recordsTotal]).to eq(3)
    expect(json[:recordsFiltered]).to eq(1)
    expect(json[:data].pluck(:order_id)).to eq([seated.id.to_s])
    expect(counts).not_to be_empty
    counts.each do |sql|
      expect(sql).not_to match(/seat_assignments|\bseats\b/), "count statement joins seats:\n#{sql}"
    end
  end

  it 'counts a code-filtered draw without the seats join' do
    code = seated.performance.performance_code
    expect(general.performance.performance_code).not_to include(code)

    json, counts = draw('code' => code.downcase)

    expect(json[:recordsTotal]).to eq(3)
    expect(json[:recordsFiltered]).to eq(1)
    expect(json[:data].pluck(:order_id)).to eq([seated.id.to_s])
    expect(counts).not_to be_empty
    counts.each do |sql|
      expect(sql).not_to match(/seat_assignments|\bseats\b/), "count statement joins seats:\n#{sql}"
    end
  end

  it 'filters by seat location and lists every seat on the matching order' do
    locations = seated.seats.map { |assignment| assignment.seat.location }
    expect(locations.uniq.size).to be >= 2

    json, = draw('seats' => locations.first.downcase)

    expect(json[:recordsTotal]).to eq(3)
    expect(json[:recordsFiltered]).to eq(1)
    expect(json[:data].pluck(:order_id)).to eq([seated.id.to_s])
    expect(json[:data].first[:seats]).to eq(ERB::Util.html_escape(locations.sort.join(', ')))
  end

  it 'counts and pages a status-filtered draw on orders alone' do
    json, counts, statements = draw('status' => Order::PROCESSED)
    ids_query = statements.find { |sql| sql.match?(/\ASELECT `orders`.`id` FROM `orders`/) }

    expect(json[:recordsFiltered]).to eq(Order.where(status: Order::PROCESSED).count)
    expect(counts).not_to be_empty
    expect(ids_query).to be_present
    (counts + [ids_query]).each do |sql|
      expect(sql).not_to match(/addresses|performances/), "statement joins more than orders:\n#{sql}"
    end
  end

  # The seats column does not sort. A stale page or a saved DataTables state
  # can still ask for it; the draw ignores that sort and falls back to the
  # orders.id tiebreak, ascending.
  it 'ignores a sort on the seats column without an error or a seats join' do
    json, _, statements = draw({}, '3', 'desc')

    expect(json[:data].first).not_to include(:error)
    expect(json[:recordsFiltered]).to eq(3)
    expect(json[:data].pluck(:order_id)).to eq([seated, general, bare].map(&:id).sort.map(&:to_s))
    statements.each do |sql|
      expect(sql).not_to match(/JOIN `seat_assignments`|JOIN `seats`|ORDER BY seats/i),
                         "statement joins or sorts by seats:\n#{sql}"
    end
  end

  describe 'sorting by name' do
    # Address callbacks derive first, middle and last name from full_name, so
    # each address is built from its full name alone.
    def address_named(full_name)
      FactoryBot.create(:address, full_name: full_name)
    end

    # The old sort key ran last, first and middle name together, which put
    # each pair below in the wrong order: AARONSONHOLLY < AARONSONIA and
    # ABELAMARIA < ABELANNE.
    let!(:aaron) { FactoryBot.create(:donation_order, address: address_named('Sonia Aaron')) }
    let!(:aaronson) { FactoryBot.create(:donation_order, address: address_named('Holly Aaronson')) }
    let!(:abela) { FactoryBot.create(:donation_order, address: address_named('Maria Abela')) }
    let!(:abel_zoe) { FactoryBot.create(:donation_order, address: address_named('Zoe Abel')) }
    let!(:abel_anne) { FactoryBot.create(:donation_order, address: address_named('Anne Abel')) }
    # An organisation stored with no last name, as imports leave them. The
    # parse would make a last name of its last word, so the columns are set
    # directly; last_first_name is what set_search_name builds from them.
    let!(:organisation) do
      address = address_named('Zenith Players')
      address.update_columns(first_name: 'Zenith Players', last_name: '', last_first_name: 'ZENITHPLAYERS')
      FactoryBot.create(:donation_order, address: address)
    end
    # Two addresses with the same name, so only the address tiebreak orders
    # them; the second holds two orders, which must stay together.
    let!(:first_twin) { address_named('Zed Zyzzyva') }
    let!(:second_twin) { address_named('Zed Zyzzyva') }
    let!(:first_twin_order) { FactoryBot.create(:donation_order, address: first_twin) }
    let!(:second_twin_orders) { FactoryBot.create_list(:donation_order, 2, address: second_twin) }

    let(:order_count) { 12 }

    # general and bare carry factory names ("Jeremy Test<n>"), which sort
    # between Quillfeather and Zyzzyva.
    let(:ascending_ids) do
      factory_named = [general, bare].sort_by { |order| [order.address.last_name, order.address_id] }
      [organisation, aaron, aaronson, abel_anne, abel_zoe, abela, seated, *factory_named, first_twin_order,
       *second_twin_orders.sort_by(&:id)].map(&:id)
    end

    def name_sorted_ids(direction, page = {})
      json, _, statements = draw({}, '2', direction, page)
      expect(json[:data].first).not_to include(:error)
      expect(json[:recordsFiltered]).to eq(order_count)
      [json[:data].pluck(:order_id).map(&:to_i), statements]
    end

    it 'stores the names the examples sort by' do
      expect(aaron.address).to have_attributes(last_name: 'Aaron', first_name: 'Sonia')
      expect(aaronson.address).to have_attributes(last_name: 'Aaronson', first_name: 'Holly')
      expect(abel_anne.address).to have_attributes(last_name: 'Abel', first_name: 'Anne')
      expect(abela.address).to have_attributes(last_name: 'Abela', first_name: 'Maria')
      expect(organisation.address.reload).to have_attributes(last_name: '', first_name: 'Zenith Players')
      expect([general, bare].map { |order| order.address.last_name }).to all(start_with('Test'))
    end

    it 'orders by last name, first name, address id and order id, all ascending' do
      ids, statements = name_sorted_ids('asc')

      expect(ids).to eq(ascending_ids)
      expect(statements.grep(/ORDER BY/)).to include(
        a_string_including('ORDER BY addresses.last_name ASC, addresses.first_name ASC, addresses.id ASC, ' \
                           'orders.id ASC LIMIT')
      )
    end

    # Orders sharing an address now tie-break on orders.id too, so they come
    # in descending id.
    it 'is the exact reverse descending, orders sharing an address included' do
      ids, statements = name_sorted_ids('desc')

      expect(ids).to eq(ascending_ids.reverse)
      expect(statements.grep(/ORDER BY/)).to include(
        a_string_including('ORDER BY addresses.last_name DESC, addresses.first_name DESC, addresses.id DESC, ' \
                           'orders.id DESC LIMIT')
      )
    end

    it 'neither repeats nor drops a row across page boundaries' do
      %w[asc desc].each do |direction|
        whole, = name_sorted_ids(direction)
        paged = [0, 5, 10].flat_map { |start| name_sorted_ids(direction, start: start, length: 5).first }

        expect(paged).to eq(whole)
        expect(paged.uniq.size).to eq(order_count)
      end
    end

    it 'returns the same page order on every draw' do
      expect(name_sorted_ids('desc').first).to eq(name_sorted_ids('desc').first)
    end
  end

  describe 'error paths' do
    let(:row_error) { 'An error occurred while processing the datatable data. Please refresh the page.' }

    def json_for(user)
      described_class.new(params, current_user: user).as_json
    end

    before { allow(Rails.logger).to receive(:error).and_call_original }

    # The rescue in #data once hid a real SQL failure: the page got one error
    # row and a 200, and no spec failed. Pin exactly what it returns.
    it 'replaces every row with one error row and logs the message when building a row raises' do
      broken_id = general.id
      allow_any_instance_of(OrderDecorator).to receive(:description_with_placed_date).and_wrap_original do |method|
        raise StandardError, 'row exploded' if method.receiver.object.id == broken_id

        method.call
      end

      json, = draw

      expect(json[:recordsTotal]).to eq(3)
      expect(json[:recordsFiltered]).to eq(3)
      expect(json[:data]).to eq([{ error: 'true', message: row_error }])
      expect(Rails.logger).to have_received(:error).with(a_string_including('row exploded'))
    end

    # get_raw_records carries its own rescue, but as_json never calls it: the
    # counts and the page read Order.allowed_for through count_scope, which
    # has no rescue, so a failing query escapes as_json (a 500) unlogged here.
    it 'lets a failing orders query escape as_json without the get_raw_records log line' do
      allow(Order).to receive(:allowed_for).and_raise(StandardError, 'query exploded')

      expect { draw }.to raise_error(StandardError, 'query exploded')
      expect(Rails.logger).not_to have_received(:error).with(a_string_including('Orders Datatable query'))
    end

    { 'no user' => -> {}, 'an unsaved user' => -> { User.new } }.each do |label, user|
      it "shows an empty table with #{label}" do
        expect(Order.count).to eq(3)

        json = json_for(user.call)

        expect(json[:recordsTotal]).to eq(0)
        expect(json[:recordsFiltered]).to eq(0)
        expect(json[:data]).to eq([])
      end
    end
  end

  # The Code column's filter reads a few words as order types; anything else
  # is a substring of the performance code.
  describe 'the Code filter' do
    let!(:flex_pass) { FactoryBot.create(:flex_pass_order) }
    let!(:membership) { FactoryBot.create(:membership_order) }
    let!(:donation) { FactoryBot.create(:donation_order) }

    # [page ids, the filtered count and the page-ids query]: the two
    # statements the filter's condition goes into (the total count and the
    # rows' visit counts carry none).
    def code_filtered(term)
      json, _, statements = draw('code' => term)
      expect(json[:data].pluck(:error)).to all(be_nil)
      ids = json[:data].pluck(:order_id).map(&:to_i)
      expect(ids).to eq(ids.sort.reverse)
      expect(json[:recordsFiltered]).to eq(ids.size)
      filtered = statements.grep(/\ASELECT (COUNT\(\*\)|`orders`.`id`) FROM `orders` LEFT OUTER JOIN `performances`/)
      expect(filtered.size).to eq(2)
      [ids, filtered]
    end

    it 'has one order of each kind' do
      expect([seated, general, bare, flex_pass, membership, donation].map(&:class))
        .to eq([TicketOrder, TicketOrder, DonationOrder, FlexPassOrder, MembershipOrder, DonationOrder])
      expect([flex_pass, membership, donation].map(&:performance_id)).to all(be_nil)
    end

    it 'matches donation orders for "donation"' do
      ids, statements = code_filtered('donation')

      expect(ids).to contain_exactly(bare.id, donation.id)
      expect(statements).to all(include("orders.type LIKE 'Donation%Order'"))
    end

    it 'matches flex pass orders for "FlexPass", case-insensitively' do
      ids, statements = code_filtered('FlexPass')

      expect(ids).to eq([flex_pass.id])
      expect(statements).to all(include("orders.type = 'FlexPassOrder'"))
    end

    %w[member Membership].each do |term|
      it "matches membership orders for \"#{term}\"" do
        ids, statements = code_filtered(term)

        expect(ids).to eq([membership.id])
        expect(statements).to all(include("orders.type = 'MembershipOrder'"))
      end
    end

    # No DonationPledgeOrder model exists (Pledge#donation_pledge_order names
    # it), so no row can carry that type: the branch is pinned by its SQL.
    it 'asks for DonationPledgeOrder rows for "pledge"' do
      ids, statements = code_filtered('pledge')

      expect(ids).to eq([])
      expect(statements).not_to be_empty
      expect(statements).to all(include("orders.type = 'DonationPledgeOrder'"))
    end

    it 'matches only the ticket order whose performance code contains any other term' do
      code = general.performance.performance_code
      expect(seated.performance.performance_code).not_to include(code)

      ids, statements = code_filtered(code.downcase)

      expect(ids).to eq([general.id])
      expect(statements).to all(include("performances.performance_code LIKE '%#{code.upcase}%'"))
    end
  end

  # Several orders per address, so orders tie on every name column and only
  # the orders.id tiebreak orders them; without it tied rows could change
  # places between LIMIT/OFFSET pages, repeating or dropping rows.
  describe 'stable paging' do
    let(:performance) { FactoryBot.create(:general_admission) }
    let(:addresses) do
      ['Pat Lindqvist', 'Robin Lindqvist', 'Sam Okafor', 'Sam Okafor', 'Kim Abbott'].map do |full_name|
        FactoryBot.create(:address, full_name: full_name)
      end
    end

    # [address index, kind, status], created round-robin so one address's
    # ids are not contiguous. Kim Abbott's only order matches neither filter.
    let(:layout) do
      [[0, :ticket, Order::PROCESSED], [1, :ticket, Order::PROCESSED], [2, :ticket, Order::HOLD],
       [3, :donation, Order::PROCESSED], [4, :donation, Order::HOLD], [0, :ticket, Order::NEW],
       [1, :donation, Order::PROCESSED], [2, :ticket, Order::PROCESSED], [3, :ticket, Order::PROCESSED],
       [0, :donation, Order::PROCESSED], [1, :donation, Order::HOLD], [3, :donation, Order::HOLD]]
    end

    let!(:orders) do
      layout.map do |address_index, kind, status|
        address = addresses[address_index]
        order = if kind == :ticket
                  FactoryBot.create(:ticket_order, :for_a_single_ticket, performance: performance, address: address)
                else
                  FactoryBot.create(:donation_order, address: address)
                end
        order.update_columns(status: status)
        order
      end
    end

    let(:code) { performance.performance_code }
    let(:all_orders) { Order.includes(:address, :performance).to_a }

    # MySQL puts NULL first ascending; names and codes here differ in letters
    # and digits only, so a case-folded Ruby comparison matches the collation.
    def compare(left, right)
      return 0 if left == right
      return -1 if left.nil?
      return 1 if right.nil?

      left.is_a?(String) ? left.downcase <=> right.downcase : left <=> right
    end

    # keys: [[proc, :asc | :desc], ...], applied in turn.
    def expected_ids(orders, keys)
      orders.sort do |a, b|
        keys.each do |key, direction|
          result = compare(key.call(a), key.call(b))
          break(direction == :desc ? -result : result) unless result.zero?
        end || 0
      end.map(&:id)
    end

    def name_keys(direction)
      [[->(o) { o.address.last_name }, direction], [->(o) { o.address.first_name }, direction],
       [->(o) { o.address_id }, direction], [->(o) { o.id }, direction]]
    end

    def ids_query(statements)
      statements.find { |sql| sql.match?(/\ASELECT `orders`.`id` FROM `orders`/) }
    end

    # Every page of +length+ rows, concatenated, plus the single full draw.
    def paged_and_whole(searches, column, direction, then_by: [], length: 2)
      whole, = draw(searches, column, direction, then_by: then_by)
      expect(whole[:data].first).not_to include(:error)
      total = whole[:recordsFiltered]
      paged = (0...total).step(length).flat_map do |start|
        json, = draw(searches, column, direction, start: start, length: length, then_by: then_by)
        json[:data].pluck(:order_id).map(&:to_i)
      end
      [paged, whole[:data].pluck(:order_id).map(&:to_i)]
    end

    def expect_stable_pages(paged, whole, expected)
      expect(paged).to eq(whole)
      expect(paged.uniq.size).to eq(paged.size)
      expect(paged).to eq(expected)
    end

    it 'has orders the filters split' do
      processed = orders.select { |order| order.reload.status == Order::PROCESSED }
      expect(processed.map(&:address_id).tally.values).to all(be >= 1)
      expect(processed.map(&:address_id).tally.values.count { |n| n >= 2 }).to be >= 3
      expect(processed.size).to be < orders.size
      expect(all_orders.count { |order| order.performance&.performance_code&.include?(code) }).to be < orders.size
    end

    {
      'a Status filter' => ->(_code) { { 'status' => Order::PROCESSED } },
      'the Code filter' => ->(code) { { 'code' => code.downcase } }
    }.each do |label, filter|
      context "with #{label} on" do
        let(:searches) { filter.call(code) }
        let(:matching) do
          all_orders.select do |order|
            searches.key?('status') ? order.status == Order::PROCESSED : order.performance&.performance_code&.include?(code)
          end
        end

        it 'matches several orders on each of at least three addresses' do
          expect(matching.map(&:address_id).tally.values.count { |n| n >= 2 }).to be >= 2
          expect(matching.map(&:address_id).uniq.size).to be >= 3
        end

        %w[asc desc].each do |direction|
          it "pages a Name sort #{direction} with every row once, one address's orders in id order" do
            paged, whole = paged_and_whole(searches, '2', direction)

            expect(paged.size).to eq(matching.size)
            expect_stable_pages(paged, whole, expected_ids(matching, name_keys(direction.to_sym)))
          end

          it "ends the Name sort #{direction} on orders.id" do
            _, _, statements = draw(searches, '2', direction)
            dir = direction.upcase

            expect(ids_query(statements)).to include(
              "ORDER BY addresses.last_name #{dir}, addresses.first_name #{dir}, addresses.id #{dir}, orders.id #{dir} LIMIT"
            )
          end
        end
      end
    end

    it 'ends a Needs review Name sort on orders.id' do
      _, _, statements = draw({ 'status' => OrdersDatatable::NEEDS_REVIEW }, '2', 'asc')

      expect(ids_query(statements)).to match(/addresses\.id ASC, orders\.id ASC LIMIT/)
    end

    %w[asc desc].each do |direction|
      it "ends an unfiltered Name sort #{direction} on orders.id" do
        _, _, statements = draw({}, '2', direction)
        dir = direction.upcase

        expect(ids_query(statements)).to include(
          "ORDER BY addresses.last_name #{dir}, addresses.first_name #{dir}, addresses.id #{dir}, orders.id #{dir} LIMIT"
        )
      end
    end

    it 'pages Name ascending then Status descending in order, ending on orders.id' do
      paged, whole = paged_and_whole({}, '2', 'asc', then_by: [%w[4 desc]])
      _, _, statements = draw({}, '2', 'asc', { then_by: [%w[4 desc]] })
      keys = name_keys(:asc).first(2) + [[->(o) { o.status }, :desc]] + name_keys(:asc).last(2)

      expect(paged.size).to eq(all_orders.size)
      expect_stable_pages(paged, whole, expected_ids(all_orders, keys))
      expect(ids_query(statements)).to include(
        'ORDER BY addresses.last_name ASC, addresses.first_name ASC, orders.status DESC, addresses.id ASC, orders.id ASC LIMIT'
      )
    end

    it 'pages Code descending then Name ascending in order, ending on orders.id' do
      paged, whole = paged_and_whole({}, '1', 'desc', then_by: [%w[2 asc]])
      _, _, statements = draw({}, '1', 'desc', { then_by: [%w[2 asc]] })
      keys = [[->(o) { o.performance&.performance_code }, :desc]] + name_keys(:asc).first(2) +
             [[->(o) { o.id }, :desc]]

      expect(paged.size).to eq(all_orders.size)
      expect_stable_pages(paged, whole, expected_ids(all_orders, keys))
      expect(ids_query(statements)).to include(
        'ORDER BY performances.performance_code DESC, addresses.last_name ASC, addresses.first_name ASC, orders.id DESC LIMIT'
      )
    end
  end
end
