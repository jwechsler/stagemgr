require 'rails_helper'

RSpec.describe TicketPrinters do
  # Every example assigns Rails.configuration.x.tktprint itself; rails_helper
  # restores the boot value afterwards, so the gitignored config/ticket_print.yml
  # never decides an outcome here.
  let(:default_service) { 'http://user:secret@tktprint.test:3000' }
  let(:second_service) { 'https://counter:hunter2@second.test' }

  def configure(config)
    Rails.configuration.x.tktprint = config
  end

  def only_named_printer
    printers = described_class.all
    expect(printers.size).to eq(1)
    printers[0]
  end

  before do
    allow(Rails.logger).to receive(:warn)
  end

  describe '.default' do
    it 'returns a printer with no handle, the default label and the configured service' do
      configure('service' => default_service)

      printer = described_class.default

      expect(printer.handle).to be_nil
      expect(printer.label).to eq('Default printer')
      expect(printer.service).to eq(default_service)
      expect(printer).to be_configured
    end

    it 'is not configured when the service is blank' do
      configure('service' => '')

      printer = described_class.default

      expect(printer.service).to be_nil
      expect(printer).not_to be_configured
    end

    it 'is not configured when the service key is missing' do
      configure({})

      expect(described_class.default).not_to be_configured
    end
  end

  describe '.all' do
    it 'returns the named printers in file order' do
      configure(
        'service' => default_service,
        'printers' => {
          'second_counter' => { 'label' => 'Second Counter', 'service' => second_service },
          'main_box_office' => { 'label' => 'Main Box Office' },
          'lobby' => { 'label' => 'Lobby' }
        }
      )

      expect(described_class.all.map(&:handle)).to eq(%w[second_counter main_box_office lobby])
    end

    it 'does not include the default printer' do
      configure('service' => default_service)

      expect(described_class.all).to eq([])
    end

    it 'gives a named printer without a service the default service' do
      configure('service' => default_service, 'printers' => { 'main_box_office' => { 'label' => 'Main Box Office' } })

      expect(only_named_printer.service).to eq(default_service)
    end

    it 'keeps a named printer its own service when it has one' do
      configure('service' => default_service, 'printers' => { 'second_counter' => { 'service' => second_service } })

      expect(only_named_printer.service).to eq(second_service)
    end

    it 'gives a named printer with a blank service the default service' do
      configure('service' => default_service, 'printers' => { 'lobby' => { 'service' => '' } })

      expect(only_named_printer.service).to eq(default_service)
    end

    it 'falls back to the humanized handle when a named printer has no label' do
      configure('service' => default_service, 'printers' => { 'main_box_office' => {} })

      expect(only_named_printer.label).to eq('Main box office')
    end

    it 'falls back to the humanized handle when a named printer has a blank label' do
      configure('service' => default_service, 'printers' => { 'main_box_office' => { 'label' => '' } })

      expect(only_named_printer.label).to eq('Main box office')
    end

    it 'stores a symbol handle as a string' do
      configure('service' => default_service, 'printers' => { lobby: { 'label' => 'Lobby' } })

      expect(only_named_printer.handle).to eq('lobby')
    end
  end

  describe '.find' do
    before do
      configure(
        'service' => default_service,
        'printers' => {
          'main_box_office' => { 'label' => 'Main Box Office' },
          'second_counter' => { 'label' => 'Second Counter', 'service' => second_service }
        }
      )
    end

    it 'returns the default printer when the handle is nil' do
      expect(described_class.find(nil)).to eq(described_class.default)
    end

    it 'returns the default printer when the handle is an empty string' do
      expect(described_class.find('')).to eq(described_class.default)
    end

    it 'does not log a warning for a blank handle' do
      described_class.find(nil)

      expect(Rails.logger).not_to have_received(:warn)
    end

    it 'returns the named printer for a string handle' do
      printer = described_class.find('second_counter')

      expect(printer.handle).to eq('second_counter')
      expect(printer.label).to eq('Second Counter')
      expect(printer.service).to eq(second_service)
    end

    it 'returns the named printer for a symbol handle' do
      expect(described_class.find(:main_box_office).label).to eq('Main Box Office')
    end

    it 'returns the default printer when the handle is unknown' do
      expect(described_class.find('basement')).to eq(described_class.default)
    end

    it 'logs a warning naming an unknown handle' do
      described_class.find('basement')

      expect(Rails.logger).to have_received(:warn).with(/no printer 'basement'/)
    end
  end

  describe '.for' do
    before do
      configure(
        'service' => default_service,
        'printers' => {
          'main_box_office' => { 'label' => 'Main Box Office' },
          'second_counter' => { 'label' => 'Second Counter', 'service' => second_service }
        }
      )
    end

    def order_at(venue)
      production = FactoryBot.create(:production, venue: venue)
      performance = FactoryBot.create(:general_admission, production: production)
      FactoryBot.create(:ticket_order, performance: performance)
    end

    it "returns the printer named by the order's venue" do
      venue = FactoryBot.create(:venue, ticket_printer: 'second_counter')

      printer = described_class.for(order_at(venue))

      expect(printer.handle).to eq('second_counter')
      expect(printer.service).to eq(second_service)
    end

    it 'returns the default printer when the venue names no printer' do
      venue = FactoryBot.create(:venue, ticket_printer: nil)

      expect(described_class.for(order_at(venue))).to eq(described_class.default)
    end

    it 'returns the default printer when the venue names a printer this environment does not define' do
      venue = FactoryBot.create(:venue, ticket_printer: 'lobby_kiosk')

      expect(described_class.for(order_at(venue))).to eq(described_class.default)
    end

    it 'routes two venues in one location to their own printers' do
      location = FactoryBot.create(:location)
      main_stage = FactoryBot.create(:venue, location: location, ticket_printer: 'main_box_office')
      studio = FactoryBot.create(:venue, location: location, ticket_printer: 'second_counter')

      expect(described_class.for(order_at(main_stage)).handle).to eq('main_box_office')
      expect(described_class.for(order_at(studio)).handle).to eq('second_counter')
    end

    it 'returns the default printer for an order with no performance' do
      expect(described_class.for(TicketOrder.new)).to eq(described_class.default)
    end

    it 'returns the default printer for a nil order' do
      expect(described_class.for(nil)).to eq(described_class.default)
    end
  end

  describe '.venues_for' do
    let!(:main_stage) { FactoryBot.create(:venue, ticket_printer: 'main_box_office') }
    let!(:second_stage) { FactoryBot.create(:venue, ticket_printer: 'second_counter') }
    let!(:unassigned) { FactoryBot.create(:venue, ticket_printer: nil) }
    let!(:undefined) { FactoryBot.create(:venue, ticket_printer: 'lobby_kiosk') }

    context 'with named printers' do
      before do
        configure(
          'service' => default_service,
          'printers' => {
            'main_box_office' => { 'label' => 'Main Box Office' },
            'second_counter' => { 'label' => 'Second Counter', 'service' => second_service }
          }
        )
      end

      it 'returns only the venues storing a named printer handle' do
        expect(described_class.venues_for(described_class.find('second_counter'))).to contain_exactly(second_stage)
      end

      it 'returns a Venue relation' do
        expect(described_class.venues_for(described_class.default)).to be_a(ActiveRecord::Relation)
      end

      it 'gives the default printer the venues with no handle and those with an undefined handle' do
        expect(described_class.venues_for(described_class.default)).to contain_exactly(unassigned, undefined)
      end

      it 'puts every venue on exactly one printer' do
        printers = described_class.all + [described_class.default]
        routed = printers.flat_map { |printer| described_class.venues_for(printer).to_a }

        expect(routed).to match_array(Venue.all.to_a)
      end
    end

    context 'with no named printers' do
      before { configure('service' => default_service) }

      it 'gives the default printer every venue' do
        expect(described_class.venues_for(described_class.default)).to match_array(Venue.all.to_a)
        expect(described_class.venues_for(described_class.default))
          .to include(main_stage, second_stage, unassigned, undefined)
      end
    end
  end

  describe '.configured?' do
    it 'is true with only a default service' do
      configure('service' => default_service)

      expect(described_class).to be_configured
    end

    it 'is true with only a named printer that has its own service' do
      configure('printers' => { 'second_counter' => { 'service' => second_service } })

      expect(described_class).to be_configured
    end

    it 'is false with neither a default nor a named service' do
      configure('service' => '', 'printers' => { 'main_box_office' => { 'label' => 'Main Box Office' } })

      expect(described_class).not_to be_configured
    end

    it 'is false with an empty config' do
      configure({})

      expect(described_class).not_to be_configured
    end
  end

  describe 'malformed config' do
    it 'treats a nil config as empty without a warning' do
      configure(nil)

      expect(described_class.default).not_to be_configured
      expect(described_class.all).to eq([])
      expect(described_class).not_to be_configured
      expect(Rails.logger).not_to have_received(:warn)
    end

    it 'ignores a config that is not a hash and logs a warning' do
      configure('http://user:secret@tktprint.test:3000')

      expect(described_class.default).not_to be_configured
      expect(described_class.all).to eq([])
      expect(Rails.logger).to have_received(:warn).with(/config is a String, not a hash/).at_least(:once)
    end

    it 'ignores a printers block that is not a hash and logs a warning' do
      configure('service' => default_service, 'printers' => %w[main_box_office])

      expect(described_class.all).to eq([])
      expect(described_class.default.service).to eq(default_service)
      expect(Rails.logger).to have_received(:warn).with(/'printers' .* is not a hash/)
    end

    it 'resolves any handle to the default printer when the printers block is not a hash' do
      configure('service' => default_service, 'printers' => 'main_box_office')

      expect(described_class.find('main_box_office')).to eq(described_class.default)
    end

    it 'treats a nil printers block as no named printers without a warning' do
      configure('service' => default_service, 'printers' => nil)

      expect(described_class.all).to eq([])
      expect(Rails.logger).not_to have_received(:warn)
    end

    it 'skips a printer entry that is not a hash, keeps the others, and logs a warning naming it' do
      configure(
        'service' => default_service,
        'printers' => {
          'broken' => 'Main Box Office',
          'lobby' => { 'label' => 'Lobby' }
        }
      )

      expect(described_class.all.map(&:handle)).to eq(%w[lobby])
      expect(Rails.logger).to have_received(:warn).with(/printer 'broken' .* is not a hash/)
    end
  end

  describe TicketPrinters::Printer do
    let(:printer) { described_class.new(handle: 'lobby', label: 'Lobby', service: 'http://lobbyuser:s3cr3tpw@lobby.test:3000') }

    it 'does not reveal the service URL or password in inspect' do
      expect(printer.inspect).not_to include('lobby.test')
      expect(printer.inspect).not_to include('s3cr3tpw')
      expect(printer.inspect).not_to include('lobbyuser')
    end

    it 'does not reveal the service URL or password in to_s' do
      expect(printer.to_s).not_to include('lobby.test')
      expect(printer.to_s).not_to include('s3cr3tpw')
    end

    it 'shows the handle, label and whether it is configured in inspect' do
      expect(printer.inspect).to eq('#<TicketPrinters::Printer handle="lobby" label="Lobby" configured=true>')
    end

    it 'does not reveal the service in an inspected collection' do
      expect([printer].inspect).not_to include('s3cr3tpw')
    end

    it 'does not reveal the service URL or password in pretty_inspect' do
      expect(printer.pretty_inspect).not_to include('lobby.test')
      expect(printer.pretty_inspect).not_to include('s3cr3tpw')
      expect(printer.pretty_inspect).not_to include('lobbyuser')
    end

    it 'pretty prints as its inspect' do
      expect(printer.pretty_inspect.chomp).to eq(printer.inspect)
    end

    it 'does not reveal the service in a pretty printed collection' do
      expect([printer].pretty_inspect).not_to include('s3cr3tpw')
    end
  end

  describe '.named' do
    before do
      Rails.configuration.x.tktprint = { 'service' => 'http://user:secret@tktprint.test:3000',
                                         'printers' => { 'main_box_office' => { 'label' => 'Main Box Office' } } }
    end

    it 'returns the named printer' do
      expect(described_class.named('main_box_office').label).to eq('Main Box Office')
    end

    it 'returns nil, not the default, for a handle the config does not define' do
      expect(described_class.named('removed_counter')).to be_nil
    end
  end

  describe '.config_problems' do
    it 'is empty for a well-formed config and for no config at all' do
      Rails.configuration.x.tktprint = { 'service' => 'http://user:secret@tktprint.test:3000',
                                         'printers' => { 'main_box_office' => { 'label' => 'Main Box Office' } } }
      expect(described_class.config_problems).to be_empty

      Rails.configuration.x.tktprint = nil
      expect(described_class.config_problems).to be_empty
    end

    it 'names a config that is not a hash' do
      Rails.configuration.x.tktprint = 'http://user:secret@tktprint.test:3000'

      expect(described_class.config_problems).to eq(['ticket_print config is a String, not a hash'])
    end

    it 'names a printers block that is not a hash' do
      Rails.configuration.x.tktprint = { 'printers' => %w[main_box_office] }

      expect(described_class.config_problems).to eq(["'printers' in config/ticket_print.yml is not a hash"])
    end

    it 'names each printer entry that is not a hash' do
      Rails.configuration.x.tktprint = { 'printers' => { 'main_box_office' => 'Main', 'second_counter' => {} } }

      expect(described_class.config_problems).to eq(["printer 'main_box_office' in config/ticket_print.yml is not a hash"])
    end

    it 'names a file entry under the reserved CSV list handle' do
      Rails.configuration.x.tktprint = { 'printers' => { 'csv_list' => { 'service' => second_service } } }

      expect(described_class.config_problems).to eq(
        ["printer 'csv_list' in config/ticket_print.yml is a reserved name (set a venue to CSV list in Admin instead)"]
      )
    end
  end

  # The CSV list exists in every environment, whatever the file says.
  describe 'the CSV list' do
    let(:csv_list) { described_class.csv_list }

    before do
      configure('service' => default_service, 'printers' => { 'main_box_office' => { 'label' => 'Main Box Office' } })
    end

    it 'has the reserved handle, its label and no service' do
      expect(csv_list.handle).to eq('csv_list')
      expect(csv_list.label).to eq('CSV list (no printing)')
      expect(csv_list.service).to be_nil
      expect(csv_list).not_to be_configured
    end

    it 'is a CSV list, and no other printer is' do
      expect(csv_list).to be_csv_list
      expect(described_class.default).not_to be_csv_list
      expect(described_class.all).to all(satisfy { |printer| !printer.csv_list? })
    end

    it 'is not part of all' do
      expect(described_class.all.map(&:handle)).to eq(%w[main_box_office])
    end

    it 'is resolved by named and find, from a string or a symbol' do
      expect(described_class.named('csv_list')).to eq(csv_list)
      expect(described_class.named(:csv_list)).to eq(csv_list)
      expect(described_class.find('csv_list')).to eq(csv_list)
      expect(Rails.logger).not_to have_received(:warn)
    end

    it 'is resolved with no ticket print config at all' do
      configure(nil)

      expect(described_class.named('csv_list')).to eq(csv_list)
    end

    it "is an order's printer when its venue is set to it" do
      venue = FactoryBot.create(:venue, ticket_printer: 'csv_list')
      production = FactoryBot.create(:production, venue: venue)
      order = FactoryBot.create(:ticket_order, performance: FactoryBot.create(:general_admission, production: production))

      expect(described_class.for(order)).to be_csv_list
    end

    it 'does not count towards configured?' do
      configure({})

      expect(described_class).not_to be_configured
    end

    context 'when the file defines a printer under the reserved handle' do
      before do
        configure('service' => default_service,
                  'printers' => { 'csv_list' => { 'label' => 'Sneaky', 'service' => second_service },
                                  'lobby' => { 'label' => 'Lobby' } })
      end

      it 'ignores the file entry' do
        expect(described_class.all.map(&:handle)).to eq(%w[lobby])
        expect(described_class.named('csv_list')).to eq(csv_list)
        expect(described_class.named('csv_list').service).to be_nil
      end
    end

    describe 'venues_for' do
      let!(:checklist_room) { FactoryBot.create(:venue, ticket_printer: 'csv_list') }
      let!(:main_stage) { FactoryBot.create(:venue, ticket_printer: 'main_box_office') }
      let!(:unassigned) { FactoryBot.create(:venue, ticket_printer: nil) }
      let!(:undefined) { FactoryBot.create(:venue, ticket_printer: 'lobby_kiosk') }

      it 'gives the CSV list the venues storing its handle' do
        expect(described_class.venues_for(csv_list)).to contain_exactly(checklist_room)
      end

      it 'leaves the CSV list venues out of the default printer' do
        expect(described_class.venues_for(described_class.default)).to contain_exactly(unassigned, undefined)
      end

      it 'puts every venue on exactly one printer, the CSV list included' do
        printers = described_class.all + [described_class.default, csv_list]
        routed = printers.flat_map { |printer| described_class.venues_for(printer).to_a }

        expect(routed).to match_array(Venue.all.to_a)
      end

      it 'leaves the CSV list venues out of the default printer when no printer is named' do
        configure('service' => default_service)

        expect(described_class.venues_for(described_class.default)).to contain_exactly(main_stage, unassigned, undefined)
      end
    end
  end
end
