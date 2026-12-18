require 'rails_helper'
require 'csv'

RSpec.describe TicketReservationsReport, type: :model do
  let(:reporting_user) { FactoryBot.create(:admin_user) }
  let(:through_date) { Date.current }
  let(:main_venue) { FactoryBot.create(:venue, ticket_printer: 'main_box_office') }
  let(:studio_venue) { FactoryBot.create(:venue, ticket_printer: 'second_counter') }
  let(:main_production) { FactoryBot.create(:production, venue: main_venue) }
  let(:main_performance) do
    FactoryBot.create(:general_admission, production: main_production,
                                          performance_code: "#{main_production.production_code}B1")
  end
  let(:printer) { TicketPrinters.named('main_box_office') }

  # Every example assigns the printer config itself; rails_helper restores the
  # boot value afterwards, so the gitignored config/ticket_print.yml never
  # decides an outcome here.
  before do
    Rails.configuration.x.tktprint = {
      'service' => 'http://tktprint.test:3000',
      'printers' => {
        'main_box_office' => { 'label' => 'Main Box Office' },
        'second_counter' => { 'label' => 'Second Counter' }
      }
    }
  end

  def processed_order(performance, address_attrs = {})
    order = FactoryBot.create(:ticket_order, :for_a_pair_of_tickets, :paid_with_cash, performance: performance)
    order.address.update_columns(address_attrs) if address_attrs.any?
    expect(order.reload.status).to eq(Order::PROCESSED)
    order
  end

  def digital_order(performance)
    venue = performance.production.venue
    FactoryBot.create(:visit_block, :digital_ticket, location: venue.location, venues: [venue])
    order = processed_order(performance)
    order.update!(digital_ticket: true)
    order
  end

  describe '.order_ids' do
    it 'includes a processed paper order for an active performance on the day at a venue on the printer' do
      order = processed_order(main_performance)

      expect(described_class.order_ids(through_date, printer)).to eq([order.id])
    end

    it 'excludes an order at a venue routed to another printer' do
      included = processed_order(main_performance)
      studio_performance = FactoryBot.create(:general_admission,
                                             production: FactoryBot.create(:production, venue: studio_venue))
      excluded = processed_order(studio_performance)

      ids = described_class.order_ids(through_date, printer)

      expect(ids).to eq([included.id])
      expect(ids).not_to include(excluded.id)
    end

    it 'excludes a digital ticket order' do
      included = processed_order(main_performance)
      digital = digital_order(main_performance)
      expect(digital.reload).to be_digital_ticket

      expect(described_class.order_ids(through_date, printer)).to eq([included.id])
    end

    it 'excludes a fulfilled order' do
      included = processed_order(main_performance)
      fulfilled = processed_order(main_performance)
      fulfilled.update_column(:status, Order::FULFILLED)

      expect(described_class.order_ids(through_date, printer)).to eq([included.id])
    end

    it 'excludes a performance on another day' do
      included = processed_order(main_performance)
      tomorrow = FactoryBot.create(:general_admission, production: main_production,
                                                       performance_date: through_date + 1.day)
      excluded = processed_order(tomorrow)
      expect(excluded.performance.performance_date).to eq(through_date + 1.day)

      expect(described_class.order_ids(through_date, printer)).to eq([included.id])
    end

    it 'orders by performance code, then the hold-under surname when present or the address surname' do
      # Same day, a different hour: times round to 15-minute blocks and must not collide.
      earlier_performance = FactoryBot.create(:general_admission,
                                              production: main_production,
                                              performance_code: "#{main_production.production_code}A1",
                                              performance_time: main_performance.performance_time + 3.hours)
      baker = processed_order(main_performance, last_name: 'Baker', first_name: 'Bea')
      adams = processed_order(main_performance, last_name: 'Zimmer', first_name: 'Zed')
      adams.update!(hold_under: 'Alice Adams')
      zorn = processed_order(earlier_performance, last_name: 'Zorn', first_name: 'John')

      expect(described_class.order_ids(through_date, printer)).to eq([zorn.id, adams.id, baker.id])
    end

    it 'does not raise for an order whose address has a blank last name' do
      order = processed_order(main_performance)
      order.address.update_column(:last_name, '')

      expect { described_class.order_ids(through_date, printer) }.not_to raise_error
      expect(described_class.order_ids(through_date, printer)).to eq([order.id])
    end
  end

  # The list Download queues: every reservation, fulfilled or not, paper or digital.
  describe '.list_order_ids' do
    it 'includes processed and fulfilled orders, paper and digital' do
      processed = processed_order(main_performance)
      fulfilled = processed_order(main_performance)
      fulfilled.update_column(:status, Order::FULFILLED)
      digital = digital_order(main_performance)
      expect(digital.reload).to be_digital_ticket

      expect(described_class.list_order_ids(through_date, printer))
        .to contain_exactly(processed.id, fulfilled.id, digital.id)
    end

    it 'excludes an order in any other status' do
      included = processed_order(main_performance)
      canceled = processed_order(main_performance)
      canceled.update_column(:status, Order::CANCELED)
      refunded = processed_order(main_performance)
      refunded.update_column(:status, Order::REFUNDED)

      expect(described_class.list_order_ids(through_date, printer)).to eq([included.id])
    end

    it 'excludes an order at a venue routed to another printer' do
      included = processed_order(main_performance)
      studio_performance = FactoryBot.create(:general_admission,
                                             production: FactoryBot.create(:production, venue: studio_venue))
      processed_order(studio_performance)

      expect(described_class.list_order_ids(through_date, printer)).to eq([included.id])
    end

    it 'excludes a performance on another day' do
      included = processed_order(main_performance)
      tomorrow = FactoryBot.create(:general_admission, production: main_production,
                                                       performance_date: through_date + 1.day)
      processed_order(tomorrow).update_column(:status, Order::FULFILLED)

      expect(described_class.list_order_ids(through_date, printer)).to eq([included.id])
    end

    it 'orders by performance code, then surname, mixing fulfilled and unfulfilled orders' do
      earlier_performance = FactoryBot.create(:general_admission,
                                              production: main_production,
                                              performance_code: "#{main_production.production_code}A1",
                                              performance_time: main_performance.performance_time + 3.hours)
      baker = processed_order(main_performance, last_name: 'Baker', first_name: 'Bea')
      adams = processed_order(main_performance, last_name: 'Adams', first_name: 'Al')
      adams.update_column(:status, Order::FULFILLED)
      zorn = processed_order(earlier_performance, last_name: 'Zorn', first_name: 'John')

      expect(described_class.list_order_ids(through_date, printer)).to eq([zorn.id, adams.id, baker.id])
    end

    it 'lists the orders at a venue set to the CSV list for the CSV list' do
      checklist_venue = FactoryBot.create(:venue, ticket_printer: 'csv_list')
      checklist_performance = FactoryBot.create(:general_admission,
                                                production: FactoryBot.create(:production, venue: checklist_venue))
      order = processed_order(checklist_performance)
      processed_order(main_performance)

      expect(described_class.list_order_ids(through_date, TicketPrinters.csv_list)).to eq([order.id])
      expect(described_class.list_order_ids(through_date, TicketPrinters.default)).to eq([])
    end

    it 'does not change .order_ids, which stays processed paper only' do
      processed = processed_order(main_performance)
      processed_order(main_performance).update_column(:status, Order::FULFILLED)
      digital_order(main_performance)

      expect(described_class.order_ids(through_date, printer)).to eq([processed.id])
    end
  end

  describe '#create' do
    let!(:first_order) { processed_order(main_performance, last_name: 'Early', first_name: 'Kate') }
    let!(:second_order) { processed_order(main_performance, last_name: 'Late', first_name: 'Lou') }

    def csv_rows(file_store)
      CSV.parse(file_store.datafile.download.force_encoding('UTF-8').delete_prefix("\uFEFF"), headers: true)
    end

    context 'with a reporting user' do
      it 'returns a FileStore owned by the user with the header row and one row per id in the given order' do
        file_store = described_class.new([second_order.id, first_order.id], reporting_user.id).create

        expect(file_store).to be_a(FileStore)
        expect(file_store.user_id).to eq(reporting_user.id)
        rows = csv_rows(file_store)
        expect(file_store.datafile.filename.to_s).to eq("ticket_reservations-#{reporting_user.id}.csv")
        expect(rows.headers).to eq(['Reserved Under', 'Performance Code', 'Tickets', 'Seats', 'Order ID',
                                    'Member ID', 'First Time', 'Donor', 'Fulfilled', 'Digital Ticket'])
        expect(rows.map { |row| row['Order ID'].to_i }).to eq([second_order.id, first_order.id])
      end

      it 'writes a yes as a check mark and a no as blank, readable back as UTF-8' do
        first_order.update_column(:status, Order::FULFILLED)

        file_store = described_class.new([first_order.id], reporting_user.id).create
        contents = file_store.datafile.download.force_encoding('UTF-8')

        expect(contents).to be_valid_encoding
        expect(contents).to start_with("\uFEFFReserved Under,")
        row = csv_rows(file_store).first
        expect(row['Fulfilled']).to eq("\u2713")
        expect(row['Digital Ticket']).to be_blank
        expect(['', "\u2713"]).to include(row['First Time'], row['Donor'])
      end

      it 'includes an order that has since been fulfilled' do
        first_order.update_column(:status, Order::FULFILLED)

        file_store = described_class.new([first_order.id, second_order.id], reporting_user.id).create

        expect(csv_rows(file_store).map { |row| row['Order ID'].to_i }).to eq([first_order.id, second_order.id])
      end

      it 'skips an id that does not exist' do
        missing_id = TicketOrder.maximum(:id) + 1000

        file_store = described_class.new([first_order.id, missing_id, second_order.id], reporting_user.id).create

        expect(csv_rows(file_store).map { |row| row['Order ID'].to_i }).to eq([first_order.id, second_order.id])
      end
    end

    context 'without a reporting user' do
      it 'returns the headers and the rows' do
        headers, rows = described_class.new([first_order.id, second_order.id]).create

        expect(headers).to eq(described_class::HEADERS)
        expect(rows.pluck(:order_id)).to eq([first_order.id, second_order.id])
      end

      it 'has no profile or last 24 months column' do
        expect(described_class::HEADERS).not_to include(:profile, :last_24_months)
      end

      it 'labels the row with the buyer as "Last, F" when the order has no hold-under name' do
        first_order.update!(hold_under: '')

        _headers, rows = described_class.new([first_order.id]).create

        row = rows.first
        expect(row[:reserved_under]).to eq('Early, K')
        expect(row[:order_id]).to eq(first_order.id)
        expect(row[:performance_code]).to eq(main_performance.performance_code)
      end

      it 'labels the row with the hold-under name as "Last, F" in place of the buyer' do
        first_order.update!(hold_under: 'Mary Jo Smith')

        _headers, rows = described_class.new([first_order.id]).create

        expect(rows.first[:reserved_under]).to eq('Smith, M')
      end

      it 'says whether each order is fulfilled' do
        second_order.update_column(:status, Order::FULFILLED)

        _headers, rows = described_class.new([first_order.id, second_order.id]).create

        expect(rows.pluck(:fulfilled)).to eq(['', "\u2713"])
      end

      it 'says whether each order has digital tickets' do
        digital = digital_order(main_performance)

        _headers, rows = described_class.new([first_order.id, digital.id]).create

        expect(rows.pluck(:digital_ticket)).to eq(['', "\u2713"])
      end

      it 'leaves seats blank for a general admission order' do
        _headers, rows = described_class.new([first_order.id]).create

        expect(rows.first[:seats]).to eq('')
      end

      it 'lists the seat labels of a reserved-seating order, sorted and comma-separated' do
        reserved = FactoryBot.create(:ticket_order, :for_a_pair_of_tickets, :paid_with_cash, :reserved_seating)
        labels = reserved.reload.seats.map { |assignment| assignment.seat.location }
        expect(labels.size).to eq(2)

        _headers, rows = described_class.new([reserved.id]).create

        expect(rows.first[:seats]).to eq(labels.sort.join(', '))
      end

      it 'puts the seats column right after tickets' do
        expect(described_class::HEADERS.index(:seats)).to eq(described_class::HEADERS.index(:tickets) + 1)
      end

      it 'ends the headers with the fulfilled and digital ticket columns' do
        expect(described_class::HEADERS.last(2)).to eq(%i[fulfilled digital_ticket])
      end

      it 'labels a hold-under order with the hold-under surname and first initial' do
        # Regression: a 4-element destructure of Address.parse_name once left
        # the surname nil, so hold-under rows printed as "K" not "Early, K".
        second_order.update!(hold_under: 'Kathleen (Kate) Early')

        _headers, rows = described_class.new([second_order.id]).create

        expect(rows.first[:reserved_under]).to eq('Early, K')
      end
    end
  end
end
