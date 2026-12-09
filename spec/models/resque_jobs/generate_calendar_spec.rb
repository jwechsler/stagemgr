require 'rails_helper'

# The subscribable .ics of everything on sale. Its name and timezone used to be
# Theater Wit's, hardcoded; they now come from the house and the application's
# own time zone.
RSpec.describe GenerateCalendar do
  let(:cache_dir) { Dir.mktmpdir }
  # Created before anything else so it wins Theater.default_theater, which picks
  # the lowest-id Default row -- the production factory makes Default rows too.
  let!(:house) { FactoryBot.create(:theater, name: 'Wilma Theater') }

  before do
    allow(Rails.configuration.x.server_config).to receive(:[]).and_call_original
    allow(Rails.configuration.x.server_config).to receive(:[]).with('static_cache_dir').and_return(cache_dir)
  end

  after { FileUtils.remove_entry(cache_dir) }

  def generate
    GenerateCalendar.perform('performances.ics')
    File.read(File.join(cache_dir, 'performances.ics'))
  end

  # A visible performance of an active production, dated far enough ahead that it
  # is both inside the calendar's window and still on sale.
  def create_performance(name:, show_description:, at: Time.zone.local(2099, 6, 15, 19, 30))
    production = FactoryBot.create(:production, name: name, show_description: show_description, theater: house,
                                                running_time: 90)
    FactoryBot.create(:performance, production: production, performance_date: at.to_date,
                                    performance_time: at)
  end

  it 'names the calendar after the house and stamps the application time zone' do
    ics = generate

    expect(ics).to include("X-WR-CALNAME:#{house.name} Performance Calendar")
    expect(ics).to include("X-WR-TIMEZONE:VALUE=TEXT:#{Time.zone.tzinfo.identifier}")
  end

  context 'with performances to export' do
    # One described, one not: a production is not required to have a blurb, and a
    # missing one must not take the whole feed down with it.
    let!(:described) { create_performance(name: 'Hamlet', show_description: 'A prince, undone.') }
    let!(:undescribed) do
      create_performance(name: 'Waiting for Godot', show_description: nil,
                         at: Time.zone.local(2099, 6, 16, 20, 0))
    end

    it 'exports every performance' do
      ics = generate

      expect(ics.scan('BEGIN:VEVENT').size).to eq(2)
      expect(ics).to include('SUMMARY:Hamlet')
      expect(ics).to include('SUMMARY:Waiting for Godot')
    end

    it 'writes each start and end as an unambiguous UTC instant' do
      ics = generate

      # ri_cal cannot emit a VTIMEZONE against TZInfo 2, so times go out in UTC;
      # clients render them in the subscriber's own zone.
      expect(ics).to include("DTSTART;VALUE=DATE-TIME:#{described.to_time_with_zone.utc.strftime('%Y%m%dT%H%M%SZ')}")
      expect(ics).to include(
        "DTEND;VALUE=DATE-TIME:#{(described.to_time_with_zone + 90.minutes).utc.strftime('%Y%m%dT%H%M%SZ')}"
      )
    end

    it 'describes the show and points at its order page' do
      ics = generate

      # ri_cal escapes commas and folds long lines, so match on comma-free runs.
      expect(ics).to include('A prince')
      expect(ics).to include('For tickets')
      expect(ics).to include(order_path(described))
    end

    it 'still links a show that has no description' do
      ics = generate

      expect(ics).to include(order_path(undescribed))
    end

    it 'omits the end time when the production has no running time' do
      undescribed.production.update_column(:running_time, nil)

      expect(generate.scan('DTEND').size).to eq(1)
    end

    it 'says nothing about Theater Wit' do
      expect(generate).not_to match(/theater ?wit/i)
    end

    def order_path(perf)
      Rails.application.routes.url_helpers.new_production_performance_order_path(
        production_id: perf.production_id, performance_id: perf.id
      )
    end
  end

  # Where the feed lands and how it gets there. Every directory here is a
  # throwaway: Rails.root is pointed at a temp dir for the app-root cases so the
  # worktree's own public/ is never written to.
  describe 'writing the feed' do
    let(:app_root) { Dir.mktmpdir }

    after { FileUtils.remove_entry(app_root) }

    def configure_dir(value)
      allow(Rails.configuration.x.server_config).to receive(:[]).with('static_cache_dir').and_return(value)
    end

    def stub_app_root
      allow(Rails).to receive(:root).and_return(Pathname.new(app_root))
    end

    def temp_files(dir)
      Dir.glob(File.join(dir, '*.tmp'))
    end

    it 'writes to public/feeds under the app root when static_cache_dir is blank' do
      configure_dir('')
      stub_app_root

      GenerateCalendar.perform('performances.ics')

      expect(File.read(File.join(app_root, 'public', 'feeds', 'performances.ics'))).to include('BEGIN:VCALENDAR')
    end

    it 'resolves a relative static_cache_dir under the app root' do
      configure_dir('tmp/calendar')
      stub_app_root

      GenerateCalendar.perform('performances.ics')

      expect(File).to exist(File.join(app_root, 'tmp', 'calendar', 'performances.ics'))
    end

    it 'uses an absolute static_cache_dir as is' do
      GenerateCalendar.perform('performances.ics')

      expect(File).to exist(File.join(cache_dir, 'performances.ics'))
    end

    it 'creates the directory when it does not exist' do
      missing = File.join(cache_dir, 'nested', 'feeds')
      configure_dir(missing)

      GenerateCalendar.perform('performances.ics')

      expect(File).to exist(File.join(missing, 'performances.ics'))
    end

    it 'keeps a filename with directory parts inside the feed directory' do
      feed_dir = File.join(cache_dir, 'feeds')
      configure_dir(feed_dir)

      GenerateCalendar.perform('../escape.ics')

      expect(File).to exist(File.join(feed_dir, 'escape.ics'))
      expect(File).not_to exist(File.join(cache_dir, 'escape.ics'))
    end

    it 'falls back to the default filename when the argument is blank' do
      GenerateCalendar.perform('')

      expect(File).to exist(File.join(cache_dir, GenerateCalendar::DEFAULT_FILENAME))
    end

    it 'leaves the feed world-readable' do
      GenerateCalendar.perform('performances.ics')

      expect(File.stat(File.join(cache_dir, 'performances.ics')).mode & 0o777).to eq(0o644)
    end

    it 'leaves no temp file behind after a successful write' do
      GenerateCalendar.perform('performances.ics')

      expect(temp_files(cache_dir)).to be_empty
    end

    context 'when replacing the feed fails' do
      let(:target) { File.join(cache_dir, 'performances.ics') }

      before { File.write(target, 'previous feed') }

      it 'removes the temp file, re-raises, and leaves the previous feed untouched when the rename fails' do
        allow(File).to receive(:rename).and_call_original
        allow(File).to receive(:rename).with(a_string_ending_with('.tmp'), target)
                                       .and_raise(Errno::EACCES, 'rename')

        expect { GenerateCalendar.perform('performances.ics') }.to raise_error(Errno::EACCES)
        expect(temp_files(cache_dir)).to be_empty
        expect(File.read(target)).to eq('previous feed')
      end

      it 'removes a half-written temp file, re-raises, and leaves the previous feed untouched when the write fails' do
        allow(File).to receive(:write).and_call_original
        allow(File).to receive(:write).with(a_string_ending_with('.tmp'), anything) do |path, _content|
          File.open(path, 'w') { |f| f.write('BEGIN:VCAL') }
          raise Errno::ENOSPC
        end

        expect { GenerateCalendar.perform('performances.ics') }.to raise_error(Errno::ENOSPC)
        expect(temp_files(cache_dir)).to be_empty
        expect(File.read(target)).to eq('previous feed')
      end
    end
  end

  # The event's LOCATION is "Venue, Location, address", dropping the location's
  # name when it repeats the venue's and the address when there is none.
  describe 'event location' do
    let(:at) { Time.zone.local(2099, 6, 15, 19, 30) }

    def create_performance_at(venue)
      production = FactoryBot.create(:production, name: 'Hamlet', theater: house, venue: venue)
      FactoryBot.create(:performance, production: production, performance_date: at.to_date, performance_time: at)
    end

    # LOCATION values, with ri_cal's line folding and comma escaping undone.
    def event_locations
      generate.gsub(/\r?\n[ \t]/, '').scan(/^LOCATION:(.*?)\r?$/).flatten.map { |value| value.gsub('\\,', ',') }
    end

    def venue_in(location_attrs, venue_name: 'Studio')
      FactoryBot.create(:venue, name: venue_name, location: FactoryBot.create(:location, **location_attrs))
    end

    it 'names the venue alone when its location shares its name and has no address' do
      create_performance_at(venue_in({ name: 'Studio' }))

      expect(event_locations).to eq(['Studio'])
    end

    it 'names the venue and its address when the location shares its name' do
      create_performance_at(venue_in({ name: 'Studio', street_address: '5 Far St', city_state_zip: 'Elsewhere, IL 60000' }))

      expect(event_locations).to eq(['Studio, 5 Far St, Elsewhere, IL 60000'])
    end

    it 'names the venue and a differently named location with no address' do
      create_performance_at(venue_in({ name: 'Annex Hall' }))

      expect(event_locations).to eq(['Studio, Annex Hall'])
    end

    it 'names the venue, the location and its address' do
      create_performance_at(venue_in({ name: 'Annex Hall', street_address: '5 Far St',
                                       city_state_zip: 'Elsewhere, IL 60000' }))

      expect(event_locations).to eq(['Studio, Annex Hall, 5 Far St, Elsewhere, IL 60000'])
    end

    it 'leaves the location unset for a production with no venue' do
      performance = create_performance_at(venue_in({ name: 'Annex Hall' }))
      performance.production.update_column(:venue_id, nil)

      ics = generate

      expect(ics.scan('BEGIN:VEVENT').size).to eq(1)
      expect(ics).not_to include('LOCATION')
    end
  end
end
