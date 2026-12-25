require 'rails_helper'
require Rails.root.join('spec/support/authorization_matrix')

# A patron's email is shown on screen to every user who reaches the patron.
# Taking email away in a file is another matter: an export or download holds
# patron email only for a user who may view email in exports, which is staff
# and the theater users of an active resident company, co-producer or the
# default theater.
RSpec.describe 'Patron email on screen and in exports', :authz, type: :request do
  include RequestLogin
  include AuthorizationMatrix::RequestHelpers

  # A patron each theater user reaches, and a production of theirs.
  reached_by = { producer_own: :patron_order_a, producer_resident_own: :patron_order_a, producer_multi: :patron_order_a,
                 producer_other: :patron_order_b, producer_default: :patron_order_default,
                 producer_copro: :patron_tag_copro }.freeze
  own_shows = { producer_own: :a, producer_resident_own: :a, producer_multi: :a, producer_other: :b,
                producer_default: :default, producer_copro: :copro, box_office: :a, administrator: :a }.freeze
  # Who may take patron email away in a file.
  exports_email = { producer_own: false, producer_other: false, producer_multi: false, producer_default: true,
                    producer_resident_own: true, producer_copro: true, box_office: true, administrator: true }.freeze

  let(:reached_by) { reached_by }
  let(:own_shows) { own_shows }
  let(:exports_email) { exports_email }

  before(:all) do
    @world = AuthorizationMatrix::World.build
    tagged = FactoryBot.create(:address, first_name: 'Matrix', last_name: 'Coprotag', full_name: 'Matrix Coprotag')
    AddressTag.create!(address: tagged, theater: @world.copro_theater, tag_label: 'Matrix List', tag_value: 'yes')
    @patron_tag_copro = tagged
    @world.patron_order_a.update_columns(email: 'screen.ticketa@example.com')
    @world.patron_order_b.update_columns(email: 'screen.ticketb@example.com')
    @world.patron_order_default.update_columns(email: 'screen.ticketdefault@example.com')
    @world.patron_donor_a.update_columns(email: 'screen.donora@example.com')
    @world.patron_donor_default.update_columns(email: 'screen.donordefault@example.com')
    tagged.update_columns(email: 'screen.coprotag@example.com')
  end

  after(:all) { DatabaseCleaner.clean_with(:deletion) }

  let(:world) { @world }
  let(:queued) { [] }

  before { allow(Resque).to receive(:enqueue) { |*job| queued << job } }

  def as(persona)
    log_in(world.user(persona))
    raise "could not log in as #{persona}" unless response.redirect?
  end

  def reached(persona)
    key = reached_by.fetch(persona)
    key == :patron_tag_copro ? @patron_tag_copro : world[key]
  end

  def own_show(persona)
    world[:"production_#{own_shows.fetch(persona)}"]
  end

  def theater_of(persona)
    own_show(persona).theater
  end

  describe 'on screen, for a patron the theater user reaches' do
    def table_params(search)
      columns = %w[id full_name email visits description].each_with_index.to_h do |column, i|
        [i.to_s, { data: column, name: '', searchable: (i.between?(1, 2) ? 'true' : 'false'), orderable: 'true',
                   search: { value: '', regex: 'false' } }]
      end
      { draw: '1', start: '0', length: '25', columns: columns,
        order: { '0' => { column: '1', dir: 'asc' } }, search: { value: search, regex: 'false' } }
    end

    AuthorizationMatrix::PRODUCERS.each do |persona|
      context "as #{persona}" do
        let(:patron) { reached(persona) }

        before { as(persona) }

        it 'is in the patron list and found by searching for it' do
          get '/admin/addresses.json', params: table_params('')
          row = response.parsed_body.fetch('data').find { |r| r['id'].to_i == patron.id }
          expect(row.to_json).to include(patron.email)

          get '/admin/addresses.json', params: table_params(patron.email.first(14))
          expect(response.parsed_body.fetch('data').map { |r| r['id'].to_i }).to include(patron.id)
        end

        it 'is on the patron page, as the text of its mail link' do
          get "/admin/addresses/#{patron.id}"

          expect(response).to have_http_status(:ok)
          expect(Nokogiri::HTML(response.body).at_css(%(a[href="mailto:#{patron.email}"]))&.text).to eq(patron.email)
        end

        it 'is in the edit form' do
          get "/admin/addresses/#{patron.id}/edit"

          expect(response).to have_http_status(:ok)
          expect(Nokogiri::HTML(response.body).at_css('input[name="address[email]"]')&.[]('value')).to eq(patron.email)
        end

        it "is in order entry's patron lookup" do
          get '/admin/addresses/autocomplete_address', params: { term: patron.full_name }

          found = response.parsed_body.find { |entry| entry['id'] == patron.id }
          expect(found).to include('email' => patron.email)
          expect(found['label']).to include(patron.email)
        end
      end
    end

    { producer_own: :ticket_order_a, producer_resident_own: :ticket_order_a, producer_multi: :ticket_order_a,
      producer_other: :ticket_order_b, producer_default: :ticket_order_default }.each do |persona, order|
      it "is on the page of an order at their theater, as #{persona}" do
        as(persona)
        get "/admin/ticket_orders/#{world[order].id}"

        expect(response).to have_http_status(:ok)
        expect(response.body).to include("mailto:#{reached(persona).email}")
        expect(response.body).not_to include('[send e-mail]')
      end
    end

    it 'is on the page of a donation credited to their theater' do
      as(:producer_own)
      get "/admin/donation_orders/#{world.donation_order_a.id}"

      expect(response).to have_http_status(:ok)
      expect(response.body).to include('mailto:screen.donora@example.com')
    end
  end

  describe 'who may view email in exports' do
    it 'is staff and the theater users of a resident company, a co-producer or the default theater' do
      granted = exports_email.keys.index_with { |persona| world.ability(persona).can?(:view_email, Address) }

      expect(granted).to eq(exports_email)
      expect(world.ability(:anonymous).can?(:view_email, Address)).to be(false)
    end
  end

  # The files, read as the report jobs write them.
  describe 'the files' do
    let(:files) { [] }

    before do
      allow_any_instance_of(Report).to receive(:write_file_data) { |_report, _path, _store, csv| files << csv }
      [ProductionAttendeeExport, DonorListExport, AudienceCohortExport].each do |job|
        allow(job).to receive(:notify_user_on_completion)
      end
    end

    # Runs the one queued job the way a worker does: with its arguments as
    # they come back out of the queue.
    def run_queued
      expect(queued.size).to eq(1)
      job, *arguments = queued.shift
      job.perform(*JSON.parse(arguments.to_json))
      expect(files.size).to eq(1)
      files.shift
    end

    def post_order_dump(persona, production = own_show(persona))
      as(persona)
      post '/admin/reports/order_dump', params: { report: { production_ids: [production.id] } }
    end

    def post_donation_dump(persona, theater = theater_of(persona))
      as(persona)
      day = Date.current
      post '/admin/reports/donation_dump',
           params: { theater_id: theater.id, starting_date_donor: (day - 1.day).iso8601,
                     ending_date_donor: (day + 1.day).iso8601 }
    end

    def post_audience_export(persona, production = own_show(persona))
      as(persona)
      post '/admin/analysis/audience_export',
           params: { target_production_id: production.id, comparison_theater_ids: [production.theater_id.to_s],
                     segment_key: 'cohort' }
    end

    describe 'the production attendees export' do
      exports_email.each do |persona, allowed|
        it "is queued #{allowed ? 'with' : 'without'} email for #{persona}" do
          post_order_dump(persona)

          expect(queued).to eq([[ProductionAttendeeExport, [own_show(persona).id], allowed, world.user(persona).id]])
        end
      end

      it 'has the buyers of the production and no email for a theater user who may not export it' do
        %i[producer_own producer_multi].each do |persona|
          post_order_dump(persona)
          csv = run_queued

          expect(csv).to include('Ticketa'), persona.to_s
          expect(csv).not_to include('@example.com'), persona.to_s
        end
      end

      it 'has the email for a theater user who may export it and for staff' do
        %i[producer_resident_own box_office administrator].each do |persona|
          post_order_dump(persona)

          expect(run_queued).to include('screen.ticketa@example.com'), persona.to_s
        end
        post_order_dump(:producer_default)
        expect(run_queued).to include('screen.ticketdefault@example.com')
      end
    end

    describe 'the donation export' do
      it 'has the donors of the theater and no email for a theater user who may not export it' do
        %i[producer_own producer_multi].each do |persona|
          post_donation_dump(persona)
          csv = run_queued

          expect(csv).to include(world.patron_donor_a.id.to_s, 'Donora'), persona.to_s
          expect(csv).not_to include('@example.com'), persona.to_s
        end
      end

      it 'has the email for a theater user who may export it and for staff' do
        %i[producer_resident_own box_office administrator].each do |persona|
          post_donation_dump(persona)

          expect(run_queued).to include('screen.donora@example.com'), persona.to_s
        end
        post_donation_dump(:producer_default)
        expect(run_queued).to include('screen.donordefault@example.com')
      end
    end

    describe 'the audience cohort export' do
      { producer_own: false, producer_multi: false, producer_other: false, producer_resident_own: true,
        producer_default: true, producer_copro: true, administrator: true }.each do |persona, allowed|
        it "is queued #{allowed ? 'with' : 'without'} email for #{persona}" do
          post_audience_export(persona)

          expect(queued.size).to eq(1)
          job, target, _theaters, segment, _window, email, _own_theaters, user = queued.first
          expect([job, target, segment, email, user])
            .to eq([AudienceCohortExport, own_show(persona).id, 'cohort', allowed, world.user(persona).id])
        end
      end

      it 'has the audience of the production and no email for a theater user who may not export it' do
        post_audience_export(:producer_own)
        csv = run_queued

        expect(csv).to include('Ticketa')
        expect(csv).not_to include('@example.com')
      end

      it 'has the email for a theater user who may export it and for an administrator' do
        %i[producer_resident_own administrator].each do |persona|
          post_audience_export(persona)

          expect(run_queued).to include('screen.ticketa@example.com'), persona.to_s
        end
      end

      it 'is not for box office staff' do
        post_audience_export(:box_office)

        expect(matrix_outcome).to be_admin_denied
        expect(queued).to be_empty
      end
    end

    describe 'once the theater that made a user resident is no longer active' do
      around do |example|
        world.resident_theater.update_columns(status: Theater::INACTIVE)
        world.copro_theater.update_columns(status: Theater::INACTIVE)
        example.run
      ensure
        world.resident_theater.update_columns(status: Theater::ACTIVE)
        world.copro_theater.update_columns(status: Theater::ACTIVE)
      end

      it 'has no email in any of the three files' do
        post_order_dump(:producer_resident_own)
        expect(queued.first[2]).to be(false)
        expect(run_queued).not_to include('@example.com')

        post_donation_dump(:producer_resident_own)
        expect(run_queued).not_to include('@example.com')

        post_audience_export(:producer_resident_own)
        expect(queued.first[5]).to be(false)
        expect(run_queued).not_to include('@example.com')

        post_order_dump(:producer_copro)
        expect(queued.first[2]).to be(false)
      end
    end
  end

  # The reports a theater user downloads straight from the page hold sales
  # figures and no patron details.
  describe 'the reports downloaded from the page' do
    it 'hold no patron email, for a theater user who may export email and one who may not' do
      %i[producer_own producer_resident_own].each do |persona|
        as(persona)
        post '/admin/reports/production_sales_by_performance',
             params: { report: { production_ids: [world.production_a.id] }, download_csv: '1' }
        expect(response.media_type).to eq('text/csv'), persona.to_s
        expect(response.body).not_to include('@example.com', 'Ticketa')

        post '/admin/reports/royalty_report',
             params: { report: { production_id: world.production_a.id }, download_csv: '1' }
        expect(response.media_type).to eq('text/csv'), persona.to_s
        expect(response.body).not_to include('@example.com', 'Ticketa')
      end
    end
  end

  # Every routed action of the two controllers is accounted for: a theater
  # user gets a page or file with no patron email, a file gated as above, or
  # a refusal. An action added to either controller fails here until it is
  # placed in one of the lists.
  describe 'every report and analysis action' do
    without_patron_email = { 'admin/reports' => %w[index show production_sales_by_performance royalty_report],
                             'admin/analysis' => %w[index audience ticket_revenue rate_of_sales advance_sales] }
    gated_by_view_email = { 'admin/reports' => %w[order_dump donation_dump], 'admin/analysis' => %w[audience_export] }
    staff_only = { 'admin/reports' => %w[attended_dump create daily_box_office_receipts destroy donations_total edit
                                         first_time_attendees flex_pass_patron_report flexpass_sales fulfill_tickets
                                         house_management_seating membership_export membership_usage
                                         mine_customer_data new resource_pull ticket_printer_status trg_dump update
                                         weekly_box_office],
                   'admin/analysis' => %w[memberships] }

    def routed(controller)
      Rails.application.routes.routes.select { |route| route.defaults[:controller] == controller }
    end

    def path_for(route)
      route.path.spec.to_s.sub('(.:format)', '').gsub(/:\w+/, AuthorizationMatrix::MISSING_ID.to_s)
    end

    def verb_for(route)
      route.verb.split('|').first.downcase.to_sym
    end

    %w[admin/reports admin/analysis].each do |controller|
      it "of #{controller} is in one of the three lists" do
        listed = without_patron_email[controller] + gated_by_view_email[controller] + staff_only[controller]

        expect(routed(controller).map { |route| route.defaults[:action] }.uniq.sort).to eq(listed.sort)
      end

      it "of #{controller} that is for staff refuses every theater user and queues nothing" do
        day = Date.current.iso8601
        params = { report: { production_id: world.production_a.id, production_ids: [world.production_a.id],
                             week_ending: day },
                   theater_id: world.theater_a.id, starting_date: day, ending_date: day, start_day: day, end_day: day,
                   through_day: day, performance_day: day, from_day: day, download_csv: '1' }

        AuthorizationMatrix::PRODUCERS.each do |persona|
          as(persona)
          routed(controller).select { |route| staff_only[controller].include?(route.defaults[:action]) }.each do |route|
            outcome = matrix_request(verb_for(route), path_for(route), params: params)

            expect(outcome).to be_admin_denied, "#{persona} #{route.defaults[:action]}: #{outcome}"
            expect(response.media_type).not_to eq('text/csv')
          end
        end
        expect(queued).to be_empty
      end
    end
  end
end
