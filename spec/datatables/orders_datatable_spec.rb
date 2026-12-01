require 'rails_helper'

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

  def params(searches = {}, order_column = '0', direction = 'desc', page = {})
    columns = column_names.each_with_index.to_h do |name, index|
      [index.to_s, { data: name, name: '', searchable: (index < 5).to_s, orderable: 'true',
                     search: { value: searches.fetch(name, ''), regex: 'false' } }]
    end
    ActionController::Parameters.new(draw: '1', start: page.fetch(:start, 0).to_s,
                                     length: page.fetch(:length, 25).to_s, columns: columns,
                                     order: { '0' => { column: order_column, dir: direction } },
                                     search: { value: '', regex: 'false' })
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

  it 'still sorts by the seats column' do
    json, = draw({}, '3')

    expect(json[:recordsFiltered]).to eq(3)
    expect(json[:data].pluck(:order_id)).to match_array([seated.id, general.id, bare.id].map(&:to_s))
  end

  describe 'sorting by seats' do
    let!(:first_single) { FactoryBot.create(:ticket_order, :for_a_single_ticket, :reserved_seating) }
    let!(:last_single) { FactoryBot.create(:ticket_order, :for_a_single_ticket, :reserved_seating) }

    # Orders on different performances can hold the same seat row, so each
    # assignment gets a seat of its own with a known location.
    def place(order, *locations)
      order.seats.reload.zip(locations) do |assignment, location|
        seat = FactoryBot.create(:seat, location: location, zone: 'A', seat_map: assignment.seat.seat_map)
        assignment.update_columns(seat_id: seat.id)
      end
    end

    before do
      place(seated, 'SORT-B2', 'SORT-E5')
      place(first_single, 'SORT-A1')
      place(last_single, 'SORT-C3')
    end

    def seat_sorted_ids(direction)
      json, _, statements = draw({}, '3', direction)
      expect(json[:data].first).not_to include(:error)
      expect(json[:recordsFiltered]).to eq(5)
      sorted = statements.grep(/ORDER BY seats\.location/)
      expect(sorted).not_to be_empty
      sorted.each do |sql|
        expect(sql).to include('JOIN `seats` ON `seats`.`id` = `seat_assignments`.`seat_id`')
      end
      json[:data].pluck(:order_id).map(&:to_i)
    end

    # An order with several seats sorts at its first seat in the sort
    # direction (lowest ascending, highest descending) and appears once.
    # Seatless orders have NULL locations, which MySQL sorts first ascending.
    it 'lists orders by seat location in both directions' do
      seatless = [general.id, bare.id]

      ids = seat_sorted_ids('asc')
      expect(ids.size).to eq(5)
      expect(ids.first(2)).to match_array(seatless)
      expect(ids.last(3)).to eq([first_single.id, seated.id, last_single.id])

      ids = seat_sorted_ids('desc')
      expect(ids.size).to eq(5)
      expect(ids.first(3)).to eq([seated.id, last_single.id, first_single.id])
      expect(ids.last(2)).to match_array(seatless)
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

    it 'orders by last name, first name and address id, all ascending' do
      ids, statements = name_sorted_ids('asc')

      expect(ids).to eq(ascending_ids)
      expect(statements.grep(/ORDER BY/)).to include(
        a_string_including('ORDER BY addresses.last_name ASC, addresses.first_name ASC, addresses.id ASC')
      )
    end

    # Orders sharing an address are not in the ORDER BY (orders.id would
    # force a filesort); they come in the join's index order, ascending id.
    it 'is the exact reverse descending, except that orders sharing an address stay in ascending id' do
      ids, statements = name_sorted_ids('desc')

      twin_orders = second_twin_orders.map(&:id).sort
      expected = (ascending_ids - twin_orders).reverse.unshift(*twin_orders)
      expect(ids).to eq(expected)
      expect(statements.grep(/ORDER BY/)).to include(
        a_string_including('ORDER BY addresses.last_name DESC, addresses.first_name DESC, addresses.id DESC')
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
end
