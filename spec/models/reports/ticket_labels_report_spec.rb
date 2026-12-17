require 'rails_helper'
require 'csv'

RSpec.describe TicketLabelsReport, type: :model do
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

  describe '#create' do
    let!(:first_order) { processed_order(main_performance, last_name: 'Early', first_name: 'Kate') }
    let!(:second_order) { processed_order(main_performance, last_name: 'Late', first_name: 'Lou') }

    def csv_rows(file_store)
      CSV.parse(file_store.datafile.download, headers: true)
    end

    context 'with a reporting user' do
      it 'returns a FileStore owned by the user with the header row and one row per id in the given order' do
        file_store = described_class.new([second_order.id, first_order.id], reporting_user.id).create

        expect(file_store).to be_a(FileStore)
        expect(file_store.user_id).to eq(reporting_user.id)
        rows = csv_rows(file_store)
        expect(rows.headers).to eq(described_class::HEADERS.map(&:to_s))
        expect(rows.map { |row| row['order_id'].to_i }).to eq([second_order.id, first_order.id])
      end

      it 'includes an order that has since been fulfilled' do
        first_order.update_column(:status, Order::FULFILLED)

        file_store = described_class.new([first_order.id, second_order.id], reporting_user.id).create

        expect(csv_rows(file_store).map { |row| row['order_id'].to_i }).to eq([first_order.id, second_order.id])
      end

      it 'skips an id that does not exist' do
        missing_id = TicketOrder.maximum(:id) + 1000

        file_store = described_class.new([first_order.id, missing_id, second_order.id], reporting_user.id).create

        expect(csv_rows(file_store).map { |row| row['order_id'].to_i }).to eq([first_order.id, second_order.id])
      end
    end

    context 'without a reporting user' do
      it 'returns the headers and the rows' do
        headers, rows = described_class.new([first_order.id, second_order.id]).create

        expect(headers).to eq(described_class::HEADERS)
        expect(rows.pluck(:order_id)).to eq([first_order.id, second_order.id])
      end

      it 'labels the row with the buyer as "Last, F", the order id and an N or R profile' do
        _headers, rows = described_class.new([first_order.id]).create

        row = rows.first
        expect(row[:reserved_under]).to eq('Early, K')
        expect(row[:order_id]).to eq(first_order.id)
        expect(row[:performance_code]).to eq(main_performance.performance_code)
        expect(row[:profile]).to match(/[NR]\z/)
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
