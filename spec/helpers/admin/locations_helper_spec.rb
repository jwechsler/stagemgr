require 'rails_helper'

RSpec.describe Admin::LocationsHelper, type: :helper do
  let(:named_printers_config) do
    { 'service' => 'http://user:secret@tktprint.test:3000',
      'printers' => { 'main_box_office' => { 'label' => 'Main Box Office' },
                      'second_counter' => { 'label' => 'Second Counter', 'service' => 'https://c:pw@second.test' } } }
  end

  def location_with(handle)
    FactoryBot.build(:location, ticket_printer: handle)
  end

  context 'with named printers' do
    before { Rails.configuration.x.tktprint = named_printers_config }

    describe '#show_ticket_printer_setting?' do
      it 'is true for a location with no stored handle' do
        expect(helper.show_ticket_printer_setting?(location_with(nil))).to be true
      end
    end

    describe '#ticket_printer_options' do
      it 'lists the default printer with a blank value first, then the named printers in file order' do
        expect(helper.ticket_printer_options(location_with(nil))).to eq(
          [['Default printer', ''], ['Main Box Office', 'main_box_office'], ['Second Counter', 'second_counter']]
        )
      end

      it 'does not append a stored handle that is defined' do
        expect(helper.ticket_printer_options(location_with('second_counter')).map(&:last))
          .to eq(['', 'main_box_office', 'second_counter'])
      end

      it 'appends an undefined stored handle with the not-configured wording and the handle as value' do
        expect(helper.ticket_printer_options(location_with('lobby_kiosk')).last).to eq(
          ['lobby_kiosk (not configured here — prints to the default)', 'lobby_kiosk']
        )
      end
    end

    describe '#ticket_printer_label' do
      it 'reads Default printer when no handle is stored' do
        expect(helper.ticket_printer_label(location_with(nil))).to eq('Default printer')
      end

      it 'reads the label of a defined handle' do
        expect(helper.ticket_printer_label(location_with('main_box_office'))).to eq('Main Box Office')
      end

      it 'reads the not-configured wording for an undefined handle' do
        expect(helper.ticket_printer_label(location_with('lobby_kiosk')))
          .to eq('lobby_kiosk (not configured here — prints to the default)')
      end
    end
  end

  context 'with no named printers' do
    before { Rails.configuration.x.tktprint = { 'service' => 'http://user:secret@tktprint.test:3000' } }

    describe '#show_ticket_printer_setting?' do
      it 'is true when the location stores a handle, so a save keeps it' do
        expect(helper.show_ticket_printer_setting?(location_with('lobby_kiosk'))).to be true
      end

      it 'is false when the location stores no handle' do
        expect(helper.show_ticket_printer_setting?(location_with(nil))).to be false
      end
    end

    describe '#ticket_printer_options' do
      it 'offers the default printer and the undefined stored handle' do
        expect(helper.ticket_printer_options(location_with('lobby_kiosk'))).to eq(
          [['Default printer', ''], ['lobby_kiosk (not configured here — prints to the default)', 'lobby_kiosk']]
        )
      end
    end
  end
end
