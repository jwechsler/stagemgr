require 'rails_helper'
require 'csv' # the helper relies on something else having loaded it

# Literal strings on purpose: these pin how report cells and CSV exports print
# dates and times, so a Rails bump that changes the formats fails here.
RSpec.describe Admin::ReportsHelper do
  let(:evening) { Time.zone.local(2026, 9, 28, 19, 30) }

  describe '.tidy_output' do
    it 'prints a time as the hour and minute' do
      expect(described_class.tidy_output(evening)).to eq(' 7:30PM')
    end

    it 'passes a date through unchanged' do
      expect(described_class.tidy_output(Date.new(2026, 9, 28))).to eq(Date.new(2026, 9, 28))
    end
  end

  describe '.save_report_as_csv' do
    it 'writes times as hour and minute and dates as ISO dates' do
      path = Rails.root.join('tmp', "reports_helper_spec_#{Process.pid}.csv").to_s
      rows = [{ performance_date: Date.new(2026, 9, 28), performance_time: evening }]

      described_class.save_report_as_csv(path, %i[performance_date performance_time], rows)

      expect(File.read(path)).to eq("performance_date,performance_time\n2026-09-28, 7:30PM\n")
    ensure
      FileUtils.rm_f(path)
    end
  end

  describe '.attendees_on_email_list_for_productions' do
    # What MyEmma::Group.find builds from Emma's 404 body for a deleted group.
    let(:missing_group) { MyEmma::Group.new('error' => 'Entity not found') }
    let(:member) { instance_double(MyEmma::Member, email: 'Pat@Example.com') }
    let(:live_group) { instance_double(MyEmma::Group, member_group_id: 22, members: [member]) }

    def production_with_group(group_id)
      instance_double(Production, use_myemma_attendee_group: group_id)
    end

    before do
      allow(MyEmma).to receive(:disabled?).and_return(false)
      allow(MyEmma::Group).to receive(:find).with('11').and_return(missing_group)
      allow(MyEmma::Group).to receive(:find).with('22').and_return(live_group)
    end

    it 'treats a group Emma no longer has as having no members' do
      expect(described_class.attendees_on_email_list_for_productions([production_with_group('11')])).to eq({})
    end

    it 'still returns the members of the other groups' do
      productions = [production_with_group('11'), production_with_group('22')]

      expect(described_class.attendees_on_email_list_for_productions(productions)).to eq('pat@example.com' => member)
    end

    it 'gives the single-production list no members for a missing group' do
      expect(described_class.attendees_on_email_list(production_with_group('11'))).to eq({})
    end
  end

  describe '#ticket_printer_options' do
    let(:service) { 'http://user:secret@tktprint.test:3000' }

    context 'with named printers' do
      before do
        Rails.configuration.x.tktprint = {
          'service' => service,
          'printers' => { 'second_counter' => { 'label' => 'Second Counter' },
                          'main_box_office' => { 'label' => 'Main Box Office' } }
        }
      end

      it 'lists the named printers in file order and no default when every venue has a named printer' do
        FactoryBot.create(:venue, ticket_printer: 'main_box_office')
        FactoryBot.create(:venue, ticket_printer: 'second_counter')

        expect(helper.ticket_printer_options).to eq(
          [['Second Counter', 'second_counter'], ['Main Box Office', 'main_box_office']]
        )
      end

      it 'appends the default printer with a blank handle when a venue has no handle' do
        FactoryBot.create(:venue, ticket_printer: 'main_box_office')
        FactoryBot.create(:venue, ticket_printer: 'second_counter')
        FactoryBot.create(:venue, ticket_printer: nil)

        expect(helper.ticket_printer_options).to eq(
          [['Second Counter', 'second_counter'], ['Main Box Office', 'main_box_office'], ['Default printer', '']]
        )
      end

      it 'appends the default printer when a venue stores a handle this environment does not define' do
        FactoryBot.create(:venue, ticket_printer: 'lobby_kiosk')

        expect(helper.ticket_printer_options.last).to eq(['Default printer', ''])
      end

      it 'leaves out a named printer no venue is set to' do
        FactoryBot.create(:venue, ticket_printer: 'main_box_office')

        expect(helper.ticket_printer_options).to eq([['Main Box Office', 'main_box_office']])
      end

      it 'offers nothing when there are no venues' do
        expect(helper.ticket_printer_options).to eq([])
      end
    end

    context 'with no named printers' do
      before { Rails.configuration.x.tktprint = { 'service' => service } }

      it 'offers only the default printer when a venue exists' do
        FactoryBot.create(:venue, ticket_printer: 'lobby_kiosk')

        expect(helper.ticket_printer_options).to eq([['Default printer', '']])
      end
    end

    # Choosing a printer with no service downloads the reservations CSV.
    context 'with printers that have no service' do
      before do
        Rails.configuration.x.tktprint = {
          'service' => '',
          'printers' => { 'main_box_office' => { 'label' => 'Main Box Office' },
                          'second_counter' => { 'label' => 'Second Counter', 'service' => service } }
        }
      end

      it 'marks only the printers without a service as CSV download' do
        FactoryBot.create(:venue, ticket_printer: 'main_box_office')
        FactoryBot.create(:venue, ticket_printer: 'second_counter')
        FactoryBot.create(:venue, ticket_printer: nil)

        expect(helper.ticket_printer_options).to eq(
          [['Main Box Office (CSV download)', 'main_box_office'], ['Second Counter', 'second_counter'],
           ['Default printer (CSV download)', '']]
        )
      end
    end

    context 'with a venue set to the CSV list' do
      before { Rails.configuration.x.tktprint = { 'service' => service } }

      it 'appends the CSV list after the default printer' do
        FactoryBot.create(:venue, ticket_printer: nil)
        FactoryBot.create(:venue, ticket_printer: 'csv_list')

        expect(helper.ticket_printer_options).to eq([['Default printer', ''], ['CSV list (no printing)', 'csv_list']])
      end

      it 'offers only the CSV list when every venue is set to it' do
        FactoryBot.create(:venue, ticket_printer: 'csv_list')

        expect(helper.ticket_printer_options).to eq([['CSV list (no printing)', 'csv_list']])
      end
    end

    it 'leaves the CSV list out when no venue is set to it' do
      Rails.configuration.x.tktprint = { 'service' => service }
      FactoryBot.create(:venue, ticket_printer: nil)

      expect(helper.ticket_printer_options.map(&:last)).not_to include('csv_list')
    end
  end

  describe '#ticket_printer_options_can_print?' do
    let(:service) { 'http://user:secret@tktprint.test:3000' }

    before do
      Rails.configuration.x.tktprint = {
        'service' => '',
        'printers' => { 'main_box_office' => { 'label' => 'Main Box Office' },
                        'second_counter' => { 'label' => 'Second Counter', 'service' => service } }
      }
    end

    it 'is true when some option has a print service' do
      expect(helper.ticket_printer_options_can_print?([['Main Box Office', 'main_box_office'],
                                                       ['Second Counter', 'second_counter']])).to be(true)
    end

    it 'is false when only printers without a service and the CSV list are offered' do
      expect(helper.ticket_printer_options_can_print?([['Main Box Office', 'main_box_office'], ['Default printer', ''],
                                                       ['CSV list (no printing)', 'csv_list']])).to be(false)
    end

    it 'is false for no options' do
      expect(helper.ticket_printer_options_can_print?([])).to be(false)
    end

    it 'lists the handles that print, the default printer as a blank handle' do
      Rails.configuration.x.tktprint = Rails.configuration.x.tktprint.merge('service' => service)

      expect(helper.ticket_printing_handles([['Main Box Office', 'main_box_office'], ['Default printer', ''],
                                             ['CSV list (no printing)', 'csv_list']])).to eq(['main_box_office', ''])
    end
  end

  describe '#ticket_printer_status_messages' do
    let(:service) { 'http://user:secret@tktprint.test:3000' }

    before do
      Rails.configuration.x.tktprint = {
        'service' => service,
        'printers' => { 'second_counter' => { 'label' => 'Second Counter' },
                        'main_box_office' => { 'label' => 'Main Box Office' } }
      }
      FactoryBot.create(:venue, ticket_printer: 'main_box_office')
      FactoryBot.create(:venue, ticket_printer: 'csv_list')
    end

    def status(printer, state)
      TicketPrinterStatus::Result.new(printer: printer, state: state)
    end

    it "checks the picker's printers, in picker order" do
      FactoryBot.create(:venue, ticket_printer: nil)
      allow(TicketPrinterStatus).to receive(:check).and_return([])

      helper.ticket_printer_status_messages

      expect(TicketPrinterStatus).to have_received(:check)
        .with([TicketPrinters.named('main_box_office'), TicketPrinters.default, TicketPrinters.csv_list])
    end

    it 'returns the message of each printer with a problem and none for a printer that answers' do
      main = TicketPrinters.named('main_box_office')
      allow(TicketPrinterStatus).to receive(:check).and_return(
        [status(main, :unreachable), status(TicketPrinters.default, :ok)]
      )

      expect(helper.ticket_printer_status_messages)
        .to eq(['Main Box Office is not responding. Use Download to get the ticket list.'])
    end

    it 'is empty when every printer answers' do
      allow(TicketPrinterStatus).to receive(:check)
        .and_return([status(TicketPrinters.named('main_box_office'), :ok)])

      expect(helper.ticket_printer_status_messages).to eq([])
    end

    it 'never includes the print service URL or its password' do
      allow(TicketPrinterStatus).to receive(:check)
        .and_return([status(TicketPrinters.named('main_box_office'), :unauthorized)])

      expect(helper.ticket_printer_status_messages.join).not_to include('secret', service)
    end
  end

  describe '#ticket_print_failure_time' do
    it 'reads the time alone for a failure today' do
      travel_to(Time.zone.local(2026, 9, 28, 21, 0)) do
        expect(helper.ticket_print_failure_time(evening)).to eq('7:30PM')
      end
    end

    it 'reads the date and the time for a failure on an earlier day' do
      travel_to(Time.zone.local(2026, 9, 29, 9, 0)) do
        expect(helper.ticket_print_failure_time(evening)).to eq('09/28/2026 7:30PM')
      end
    end
  end

  describe '#ticket_print_failure_messages' do
    before do
      Rails.configuration.x.tktprint = {
        'service' => 'http://user:secret@tktprint.test:3000',
        'printers' => { 'second_counter' => { 'label' => 'Second Counter' } }
      }
    end

    it 'is empty when no print job has failed' do
      expect(helper.ticket_print_failure_messages).to eq([])
    end

    it 'names each failed printer and the time, newest first, and points to Download' do
      travel_to(Time.zone.local(2026, 9, 28, 18, 15)) { TicketPrintFailures.record(TicketPrinters.default) }
      travel_to(Time.zone.local(2026, 9, 28, 19, 30)) { TicketPrintFailures.record(TicketPrinters.named('second_counter')) }

      travel_to(Time.zone.local(2026, 9, 28, 20, 0)) do
        expect(helper.ticket_print_failure_messages).to eq(
          ['Printing to Second Counter failed at 7:30PM. Use Download to get the ticket list. ' \
           'This notice clears when a print job to that printer succeeds.',
           'Printing to Default printer failed at 6:15PM. Use Download to get the ticket list. ' \
           'This notice clears when a print job to that printer succeeds.']
        )
      end
    end

    it 'never includes the print service URL or its password' do
      TicketPrintFailures.record(TicketPrinters.default)

      expect(helper.ticket_print_failure_messages.join).not_to include('secret')
    end
  end
end
