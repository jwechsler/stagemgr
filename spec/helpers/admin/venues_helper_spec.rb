require 'rails_helper'

RSpec.describe Admin::VenuesHelper, type: :helper do
  let(:not_configured) { 'lobby_kiosk (not configured here — prints to the default)' }
  let(:csv_list_option) { ['CSV list (no printing)', 'csv_list'] }
  let(:named_printers_config) do
    { 'service' => 'http://user:secret@tktprint.test:3000',
      'printers' => { 'main_box_office' => { 'label' => 'Main Box Office' },
                      'second_counter' => { 'label' => 'Second Counter', 'service' => 'https://c:pw@second.test' } } }
  end

  def venue_with(handle)
    FactoryBot.build(:venue, ticket_printer: handle)
  end

  context 'with named printers' do
    before { Rails.configuration.x.tktprint = named_printers_config }

    describe '#venue_ticket_printer_options' do
      it 'lists the default printer with a blank value first, then the named printers in file order, then the CSV list' do
        expect(helper.venue_ticket_printer_options(venue_with(nil))).to eq(
          [['Default printer', ''], ['Main Box Office', 'main_box_office'], ['Second Counter', 'second_counter'],
           csv_list_option]
        )
      end

      it 'does not append a stored handle that is defined' do
        expect(helper.venue_ticket_printer_options(venue_with('second_counter')).map(&:last))
          .to eq(['', 'main_box_office', 'second_counter', 'csv_list'])
      end

      it 'does not append the CSV list a second time for a venue set to it' do
        expect(helper.venue_ticket_printer_options(venue_with('csv_list')).count(csv_list_option)).to eq(1)
      end

      it 'appends an undefined stored handle with the not-configured wording and the handle as value' do
        expect(helper.venue_ticket_printer_options(venue_with('lobby_kiosk')).last)
          .to eq([not_configured, 'lobby_kiosk'])
      end
    end

    describe '#venue_ticket_printer_label' do
      it 'reads Default printer when no handle is stored' do
        expect(helper.venue_ticket_printer_label(venue_with(nil))).to eq('Default printer')
      end

      it 'reads the label of a defined handle' do
        expect(helper.venue_ticket_printer_label(venue_with('main_box_office'))).to eq('Main Box Office')
      end

      it 'reads the CSV list label for a venue set to the CSV list' do
        expect(helper.venue_ticket_printer_label(venue_with('csv_list'))).to eq('CSV list (no printing)')
      end

      it 'reads the not-configured wording for an undefined handle' do
        expect(helper.venue_ticket_printer_label(venue_with('lobby_kiosk'))).to eq(not_configured)
      end
    end
  end

  context 'with no named printers' do
    before { Rails.configuration.x.tktprint = { 'service' => 'http://user:secret@tktprint.test:3000' } }

    describe '#venue_ticket_printer_options' do
      it 'offers the default printer, the CSV list and the undefined stored handle' do
        expect(helper.venue_ticket_printer_options(venue_with('lobby_kiosk'))).to eq(
          [['Default printer', ''], csv_list_option, [not_configured, 'lobby_kiosk']]
        )
      end

      it 'offers the default printer and the CSV list when the venue stores no handle' do
        expect(helper.venue_ticket_printer_options(venue_with(nil))).to eq([['Default printer', ''], csv_list_option])
      end
    end

    describe '#venue_ticket_printer_label' do
      it 'reads the not-configured wording for any stored handle' do
        expect(helper.venue_ticket_printer_label(venue_with('lobby_kiosk'))).to eq(not_configured)
      end

      it 'reads the CSV list label for a venue set to the CSV list' do
        expect(helper.venue_ticket_printer_label(venue_with('csv_list'))).to eq('CSV list (no printing)')
      end
    end
  end

  context 'with no ticket print config at all' do
    before { Rails.configuration.x.tktprint = nil }

    it 'still offers the CSV list' do
      expect(helper.venue_ticket_printer_options(venue_with(nil))).to eq([['Default printer', ''], csv_list_option])
    end
  end
end
