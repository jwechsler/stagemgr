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
        FactoryBot.create(:venue, ticket_printer: nil)

        expect(helper.ticket_printer_options).to eq(
          [['Second Counter', 'second_counter'], ['Main Box Office', 'main_box_office'], ['Default printer', '']]
        )
      end

      it 'appends the default printer when a venue stores a handle this environment does not define' do
        FactoryBot.create(:venue, ticket_printer: 'lobby_kiosk')

        expect(helper.ticket_printer_options.last).to eq(['Default printer', ''])
      end

      it 'lists only the named printers when there are no venues' do
        expect(helper.ticket_printer_options.map(&:last)).to eq(%w[second_counter main_box_office])
      end
    end

    context 'with no named printers' do
      before { Rails.configuration.x.tktprint = { 'service' => service } }

      it 'offers only the default printer when a venue exists' do
        FactoryBot.create(:venue, ticket_printer: 'lobby_kiosk')

        expect(helper.ticket_printer_options).to eq([['Default printer', '']])
      end
    end

    # Choosing a printer with no service downloads the labels CSV.
    context 'with printers that have no service' do
      before do
        Rails.configuration.x.tktprint = {
          'service' => '',
          'printers' => { 'main_box_office' => { 'label' => 'Main Box Office' },
                          'second_counter' => { 'label' => 'Second Counter', 'service' => service } }
        }
      end

      it 'marks only the printers without a service as CSV download' do
        FactoryBot.create(:venue, ticket_printer: nil)

        expect(helper.ticket_printer_options).to eq(
          [['Main Box Office (CSV download)', 'main_box_office'], ['Second Counter', 'second_counter'],
           ['Default printer (CSV download)', '']]
        )
      end
    end
  end
end
