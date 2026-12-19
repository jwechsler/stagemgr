require 'rails_helper'
require 'stripe_mock'

# Reserved-seating ticket orders keep one TicketLineItem per seat, linked by
# seat_assignment_id. The import used to build one aggregated, unlinked line
# item for all of a row's seats.
RSpec.describe BulkOrderImport do
  before { StripeMock.start }
  after  { StripeMock.stop }

  let(:user) { User.create!(email: 'importer@example.com', password: 'sekritsekrit') }
  let(:performance) { FactoryBot.create(:reserved_seating) }
  let(:production) { performance.production }
  let(:ticket_class) { production.ticket_classes.where(holds_seats: true).order(:id).first }
  let(:seat_assignments) { SeatAssignment.available_seat_assignments(performance).sort_by(&:id) }

  def filestore_for(csv)
    file_store = FileStore.new(user: user, worker: FileStore::IMPORT, notes: 'Order import')
    file_store.datafile.attach(io: StringIO.new(csv), filename: 'orders.csv', content_type: 'text/csv')
    file_store.save!
    file_store
  end

  def run(seating: nil, count: nil, payment_type_id: FactoryBot.create(:cash_payment_type).id.to_s)
    csv = <<~CSV
      PerformanceCode,TicketClass,Seating,NumberOfTickets,FullName,EmailAddress
      #{performance.performance_code},#{ticket_class.class_code},"#{seating}",#{count},Casey Patron,patron@example.com
    CSV
    described_class.perform(filestore_for(csv).id, production.theater_id, payment_type_id, false)
  end

  def result_rows
    CSV.parse(FileStore.where(worker: FileStore::REPORT).order(:id).last.datafile.download, headers: true)
  end

  def locations(sas)
    sas.map { |sa| Seat.find(sa.seat_id).location }
  end

  context 'with a Seating list' do
    let(:picked) { seat_assignments.first(2) }

    it 'creates one linked line item per seat' do
      run(seating: locations(picked).join(','))

      order = TicketOrder.last
      expect(order.ticket_line_items.map { |li| [li.ticket_count, li.ticket_class_id, li.seat_assignment_id] })
        .to match_array(picked.map { |sa| [1, ticket_class.id, sa.id] })
      expect(SeatAssignment.where(id: picked.map(&:id)).pluck(:status, :order_uuid, :ticket_class_id).uniq)
        .to eq([[SeatAssignment::ASSIGNED, order.uuid, ticket_class.id]])
    end

    it 'puts the EmailAddress on the customer' do
      run(seating: locations(picked).join(','))
      expect(TicketOrder.last.address.email).to eq('patron@example.com')
    end

    it 'accepts spaces after the commas' do
      run(seating: locations(picked).join(', '))
      expect(TicketOrder.last.ticket_line_items.map(&:seat_assignment_id)).to match_array(picked.map(&:id))
    end

    it 'holds the seats when there is no payment type' do
      run(seating: locations(picked).join(','), payment_type_id: '')
      order = TicketOrder.last
      expect(order.status).to eq(Order::HOLD)
      expect(order.ticket_line_items.map(&:seat_assignment_id)).to match_array(picked.map(&:id))
    end

    it 'rejects a row that lists the same seat twice' do
      seat = locations(picked).first
      expect { run(seating: "#{seat},#{seat}") }.not_to change(TicketOrder, :count)
      expect(seat_assignments.first.reload.order_uuid).to be_nil
    end
  end

  it 'keeps a single counted line item for general admission rows' do
    ga = FactoryBot.create(:general_admission)
    ga_class = ga.production.ticket_classes.where(holds_seats: true).order(:id).first
    csv = <<~CSV
      PerformanceCode,TicketClass,NumberOfTickets,FullName,EmailAddress
      #{ga.performance_code},#{ga_class.class_code},3,Casey Patron,patron@example.com
    CSV
    described_class.perform(filestore_for(csv).id, ga.production.theater_id,
                            FactoryBot.create(:cash_payment_type).id.to_s, false)

    expect(TicketOrder.last.ticket_line_items.map { |li| [li.ticket_count, li.seat_assignment_id] }).to eq([[3, nil]])
  end

  # A file with header "seating" (lowercase) used to have its seats ignored, so
  # every row failed because its seats did not match its ticket count.
  it 'reads headers whatever their case or surrounding spaces' do
    picked = seat_assignments.first(3)
    csv = <<~CSV
      performancecode , TICKETCLASS,seating,numberoftickets,fullname,emailaddress
      #{performance.performance_code},#{ticket_class.class_code},"#{locations(picked).join(',')}",3,Casey Patron,patron@example.com
    CSV
    described_class.perform(filestore_for(csv).id, production.theater_id,
                            FactoryBot.create(:cash_payment_type).id.to_s, false)

    order = TicketOrder.last
    expect(result_rows.pluck('Error')).to eq([nil])
    expect(order.ticket_line_items.map { |li| [li.ticket_count, li.seat_assignment_id] })
      .to match_array(picked.map { |sa| [1, sa.id] })
    expect(order.address.email).to eq('patron@example.com')
  end

  it 'uses the first of two Seating columns that differ only by case' do
    first, second = seat_assignments.first(2)
    csv = <<~CSV
      PerformanceCode,TicketClass,Seating,FullName,EmailAddress,seating
      #{performance.performance_code},#{ticket_class.class_code},#{locations([first]).first},Casey Patron,patron@example.com,#{locations([second]).first}
    CSV
    described_class.perform(filestore_for(csv).id, production.theater_id,
                            FactoryBot.create(:cash_payment_type).id.to_s, false)

    expect(TicketOrder.last.ticket_line_items.map(&:seat_assignment_id)).to eq([first.id])
    expect(second.reload.order_uuid).to be_nil
  end

  context 'when a reserved-seating row has no Seating' do
    it 'rejects a seat-holding ticket class and names the production' do
      expect { run(count: 2) }.not_to change(TicketOrder, :count)
      expect(result_rows.first['Error']).to include("Seating is required: #{production.name} has reserved seating")
    end

    it 'imports a ticket class that holds no seats as a counted line item' do
      no_seat_class = FactoryBot.create(:ticket_class, class_code: 'NOSEAT', production: production,
                                                       holds_seats: false)
      FactoryBot.create(:ticket_class_allocation, performance: performance, ticket_class: no_seat_class)
      csv = <<~CSV
        PerformanceCode,TicketClass,NumberOfTickets,FullName,EmailAddress
        #{performance.performance_code},NOSEAT,2,Casey Patron,patron@example.com
      CSV

      expect do
        described_class.perform(filestore_for(csv).id, production.theater_id,
                                FactoryBot.create(:cash_payment_type).id.to_s, false)
      end.to change(TicketOrder, :count).by(1)
      expect(result_rows.pluck('Error')).to eq([nil])
      expect(TicketOrder.last.ticket_line_items.map { |li| [li.ticket_count, li.ticket_class_id, li.seat_assignment_id] })
        .to eq([[2, no_seat_class.id, nil]])
    end
  end

  it 'rejects a ticket class the production does not have' do
    csv = <<~CSV
      PerformanceCode,TicketClass,Seating,FullName,EmailAddress
      #{performance.performance_code},NOSUCH,"#{locations(seat_assignments.first(1)).first}",Casey Patron,patron@example.com
    CSV

    expect do
      described_class.perform(filestore_for(csv).id, production.theater_id,
                              FactoryBot.create(:cash_payment_type).id.to_s, false)
    end.not_to change(TicketOrder, :count)
    expect(result_rows.first['Error']).to include("Unknown ticket class 'NOSUCH'")
  end

  describe 'a file missing a required column' do
    def refused_notes(csv)
      file_store = filestore_for(csv)
      expect do
        described_class.perform(file_store.id, production.theater_id, FactoryBot.create(:cash_payment_type).id.to_s,
                                false)
      end.not_to change(TicketOrder, :count)
      file_store.reload.notes
    end

    it 'refuses a file without PerformanceCode before processing any row' do
      notes = refused_notes(<<~CSV)
        TicketClass,Seating,FullName,EmailAddress
        #{ticket_class.class_code},"#{locations(seat_assignments.first(1)).first}",Casey Patron,patron@example.com
      CSV

      expect(notes).to eq('Error: Missing required column: PerformanceCode')
      expect(FileStore.where(worker: FileStore::REPORT)).to be_empty
    end

    it 'refuses a file without TicketClass before processing any row' do
      notes = refused_notes(<<~CSV)
        PerformanceCode,Seating,FullName,EmailAddress
        #{performance.performance_code},"#{locations(seat_assignments.first(1)).first}",Casey Patron,patron@example.com
      CSV

      expect(notes).to eq('Error: Missing required column: TicketClass')
      expect(FileStore.where(worker: FileStore::REPORT)).to be_empty
    end

    it 'names both columns when both are missing' do
      notes = refused_notes("FullName,EmailAddress\nCasey Patron,patron@example.com\n")

      expect(notes).to eq('Error: Missing required columns: PerformanceCode, TicketClass')
    end
  end
end
