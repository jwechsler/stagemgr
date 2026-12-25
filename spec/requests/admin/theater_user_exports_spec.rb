require 'rails_helper'
require Rails.root.join('spec/support/authorization_matrix')
require Rails.root.join('spec/support/request_login')

# Reports and exports for a theater user cover their own productions and
# theaters only. Every production, theater or cohort named in a request is
# looked up among the records the user may read, and a queued export makes
# the same test again when it runs.
RSpec.describe 'Reports and exports for a theater user', :authz, type: :request do
  include RequestLogin
  include AuthorizationMatrix::RequestHelpers

  # A theater and a production each theater user does not belong to.
  foreign = { producer_own: :b, producer_other: :a, producer_default: :a, producer_resident_own: :b,
              producer_multi: :b, producer_copro: :a }.freeze
  own = { producer_own: :a, producer_other: :b, producer_default: :default, producer_resident_own: :a,
          producer_multi: :a, producer_copro: :copro, box_office: :a, administrator: :a }.freeze

  let(:foreign) { foreign }
  let(:own) { own }

  before(:all) { @world = AuthorizationMatrix::World.build }
  after(:all) { DatabaseCleaner.clean_with(:deletion) }

  let(:world) { @world }
  let(:queued) { [] }
  let(:day) { Date.current }

  before { allow(Resque).to receive(:enqueue) { |*job| queued << job } }

  def as(persona)
    log_in(world.user(persona))
    raise "could not log in as #{persona}" unless response.redirect?
  end

  def theater(suffix)
    world[{ default: :default_theater, copro: :copro_theater }.fetch(suffix, :"theater_#{suffix}")]
  end

  def own_theater(persona)
    theater(own.fetch(persona))
  end

  def foreign_theater(persona)
    theater(foreign.fetch(persona))
  end

  def own_show(persona)
    world[:"production_#{own.fetch(persona)}"]
  end

  def foreign_show(persona)
    world[:"production_#{foreign.fetch(persona)}"]
  end

  def donation_params(theater_id)
    { theater_id: theater_id, starting_date_donor: (day - 1.day).iso8601, ending_date_donor: (day + 1.day).iso8601 }
  end

  describe 'the donation export' do
    AuthorizationMatrix::PRODUCERS.each do |persona|
      it "is queued for a theater of #{persona}, with the arguments it always had" do
        as(persona)
        post '/admin/reports/donation_dump', params: donation_params(own_theater(persona).id)

        user = world.user(persona)
        expect(queued).to eq([[DonorListExport, day - 1.day, day + 1.day, own_theater(persona).id, user.id,
                               user.theater_ids]])
        expect(response).to redirect_to('/admin/reports')
      end

      it "is refused for a theater #{persona} does not belong to, as for an id no theater has" do
        as(persona)
        post '/admin/reports/donation_dump', params: donation_params(foreign_theater(persona).id)
        refused = matrix_outcome
        post '/admin/reports/donation_dump', params: donation_params(AuthorizationMatrix::MISSING_ID)
        missing = matrix_outcome

        expect(refused).to be_admin_denied
        expect(missing.signature).to eq(refused.signature)
        expect(queued).to be_empty
      end
    end

    it 'is refused when no theater, or several, are named' do
      as(:producer_own)
      [{}, { theater_id: '' }, { theater_id: [world.theater_b.id, world.theater_a.id] },
       { theater_id: { id: world.theater_b.id } }, { theater_id: "#{world.theater_b.id} OR 1=1" }].each do |extra|
        post '/admin/reports/donation_dump', params: donation_params(nil).except(:theater_id).merge(extra)

        expect(matrix_outcome).not_to be_authorized, extra.inspect
      end
      expect(queued).to be_empty
    end

    it 'is queued for any theater for staff' do
      %i[box_office administrator].each do |persona|
        as(persona)
        post '/admin/reports/donation_dump', params: donation_params(world.theater_b.id)
      end

      expect(queued.pluck(0)).to eq([DonorListExport, DonorListExport])
      expect(queued.pluck(3)).to eq([world.theater_b.id, world.theater_b.id])
    end
  end

  describe 'the production attendees export' do
    AuthorizationMatrix::PRODUCERS.each do |persona|
      it "leaves out productions #{persona} may not read" do
        as(persona)
        post '/admin/reports/order_dump',
             params: { report: { production_ids: [foreign_show(persona).id, own_show(persona).id] } }

        expect(queued.size).to eq(1)
        expect(queued.first[0..1]).to eq([ProductionAttendeeExport, [own_show(persona).id]])
      end

      it "queues nothing when #{persona} names only productions they may not read" do
        as(persona)
        post '/admin/reports/order_dump', params: { report: { production_ids: [foreign_show(persona).id] } }

        expect(queued).to be_empty
        expect(flash[:error]).to include('Select at least one production')
      end
    end
  end

  describe 'the sales by performance report' do
    it 'shows only the productions the user may read' do
      as(:producer_own)
      post '/admin/reports/production_sales_by_performance',
           params: { report: { production_ids: [world.production_b.id, world.production_a.id] } }

      expect(response).to have_http_status(:ok)
      expect(response.body).to include(world.production_a.name)
      expect(response.body).not_to include(world.production_b.name)
    end

    it 'shows nothing for a production the user may not read, under either parameter name' do
      as(:producer_own)
      [{ production_ids: [world.production_b.id] }, { production_id: world.production_b.id }].each do |report|
        post '/admin/reports/production_sales_by_performance', params: { report: report, download_csv: '1' }

        expect(flash[:error]).to include('Select at least one production'), report.inspect
        expect(response.body).not_to include(world.production_b.name), report.inspect
      end
    end
  end

  describe 'the royalty report' do
    it 'is refused for a production the user may not read, as for an id no production has' do
      as(:producer_own)
      post '/admin/reports/royalty_report', params: { report: { production_id: world.production_b.id } }
      refused = matrix_outcome
      post '/admin/reports/royalty_report', params: { report: { production_id: AuthorizationMatrix::MISSING_ID } }

      expect(refused).to be_admin_denied
      expect(matrix_outcome.signature).to eq(refused.signature)
    end
  end

  describe 'the TRG production export' do
    it 'is refused to every theater user, for their own production too' do
      AuthorizationMatrix::PRODUCERS.each do |persona|
        as(persona)
        post '/admin/reports/trg_dump', params: { report: { production_id: own_show(persona).id } }

        expect(matrix_outcome).to be_admin_denied, persona.to_s
      end
      expect(queued).to be_empty
    end

    it 'is not offered to a theater user on the reports page' do
      as(:producer_default)
      get '/admin/reports'

      expect(response).to have_http_status(:ok)
      expect(response.body).not_to include('/admin/reports/trg_dump')
      expect(response.body).to include('/admin/reports/order_dump', '/admin/reports/donation_dump')
    end
  end

  describe 'the audience cohort export' do
    def export_params(persona, **extra)
      { target_production_id: own_show(persona).id, comparison_theater_ids: [own_theater(persona).id.to_s],
        segment_key: 'cohort' }.merge(extra)
    end

    it 'is queued for a cohort of an own production' do
      as(:producer_own)
      post '/admin/analysis/audience_export', params: export_params(:producer_own)
      post '/admin/analysis/audience_export',
           params: export_params(:producer_own, segment_key: 'returning_vs_comparison', window_label: '1 year')

      expect(queued.pluck(0..4))
        .to eq([[AudienceCohortExport, world.production_a.id, [world.theater_a.id], 'cohort', nil],
                [AudienceCohortExport, world.production_a.id, [world.theater_a.id], 'returning_vs_comparison',
                 '1 year']])
    end

    it 'is refused for a target production the user may not read' do
      as(:producer_own)
      post '/admin/analysis/audience_export',
           params: export_params(:producer_own, target_production_id: world.production_b.id)

      expect(matrix_outcome).to be_admin_denied
      expect(queued).to be_empty
    end

    it 'leaves out comparison theaters the user may not read' do
      as(:producer_multi)
      post '/admin/analysis/audience_export',
           params: export_params(:producer_multi, comparison_theater_ids: [world.theater_a.id, world.theater_b.id])

      expect(queued.pluck(2)).to eq([[world.theater_a.id]])
    end

    ['', 'everyone', 'cohort; drop table addresses', 'previous_production:', 'previous_production:abc',
     'previous_production:1 or 1=1', 'COHORT', 'first_time_vs_comparison'].each do |key|
      it "is refused for the cohort name #{key.inspect}, by staff too" do
        %i[producer_own administrator].each do |persona|
          as(persona)
          post '/admin/analysis/audience_export', params: export_params(persona, segment_key: key)

          expect(flash[:error]).to eq('That cohort cannot be exported.'), persona.to_s
        end
        expect(queued).to be_empty
      end
    end

    it 'is refused for a window that is not one of the windows offered' do
      as(:producer_own)
      ['10 years', 'Ever; --', %w[Ever]].each do |window|
        post '/admin/analysis/audience_export',
             params: export_params(:producer_own, segment_key: 'returning_vs_comparison', window_label: window)

        expect(flash[:error]).to eq('That cohort cannot be exported.'), window.inspect
      end
      expect(queued).to be_empty
    end

    it 'is queued for the returning audience of a previous production the user may read' do
      as(:producer_multi)
      post '/admin/analysis/audience_export',
           params: export_params(:producer_multi, segment_key: "previous_production:#{world.production_c.id}")

      expect(queued.pluck(3)).to eq(["previous_production:#{world.production_c.id}"])
    end

    it 'is refused for a previous production the user may not read, as for an id no production has' do
      as(:producer_own)
      post '/admin/analysis/audience_export',
           params: export_params(:producer_own, segment_key: "previous_production:#{world.production_b.id}")
      refused = matrix_outcome
      post '/admin/analysis/audience_export',
           params: export_params(:producer_own, segment_key: "previous_production:#{AuthorizationMatrix::MISSING_ID}")

      expect(refused.error).to eq('That cohort cannot be exported.')
      expect(matrix_outcome.signature).to eq(refused.signature)
      expect(queued).to be_empty
    end

    it 'is refused to a theater user for the facility-wide cohorts' do
      as(:producer_default)
      AudienceAnalysis::FACILITY_SEGMENTS.each do |key|
        post '/admin/analysis/audience_export',
             params: export_params(:producer_default, segment_key: key, window_label: 'Ever')

        expect(flash[:error]).to include('Only administrators'), key
      end
      expect(queued).to be_empty
    end
  end

  # The jobs, called as a worker calls them, with arguments nobody checked.
  describe 'a queued export, when it runs' do
    let(:files) { [] }
    let(:reports) { [] }

    before do
      allow_any_instance_of(Report).to receive(:write_file_data) do |report, _path, _store, csv|
        reports << report
        files << csv
      end
      [ProductionAttendeeExport, DonorListExport, AudienceCohortExport, TrgProductionAttendeeExportJob].each do |job|
        allow(job).to receive(:notify_user_on_completion)
      end
    end

    def perform(job, *arguments)
      job.perform(*JSON.parse(arguments.to_json))
    end

    def user_id(persona)
      world.user(persona).id
    end

    def expect_nothing_built
      expect(files).to be_empty
      [ProductionAttendeeExport, DonorListExport, AudienceCohortExport, TrgProductionAttendeeExportJob].each do |job|
        expect(job).not_to have_received(:notify_user_on_completion)
      end
    end

    describe 'the donation export' do
      it 'builds the file for a theater of the reporting user' do
        perform(DonorListExport, day - 1.day, day + 1.day, world.theater_a.id, user_id(:producer_own), [])

        expect(files.size).to eq(1)
        expect(files.first).to include('Donora')
      end

      it 'builds no file for a theater the reporting user does not belong to' do
        AuthorizationMatrix::PRODUCERS.each do |persona|
          perform(DonorListExport, day - 1.day, day + 1.day, foreign_theater(persona).id, user_id(persona),
                  [foreign_theater(persona).id])
        end

        expect_nothing_built
      end

      it 'builds no file for an id no theater has, or a user who does not exist' do
        perform(DonorListExport, day - 1.day, day + 1.day, AuthorizationMatrix::MISSING_ID, user_id(:administrator), [])
        perform(DonorListExport, day - 1.day, day + 1.day, world.theater_a.id, AuthorizationMatrix::MISSING_ID, [])
        perform(DonorListExport, day - 1.day, day + 1.day, world.theater_a.id, nil, [])

        expect_nothing_built
      end

      it 'builds the file for any theater for staff' do
        perform(DonorListExport, day - 1.day, day + 1.day, world.theater_b.id, user_id(:box_office), [])

        expect(files.size).to eq(1)
        expect(files.first).to include('Donorb')
      end

      it "has the External ID of the theater exported for a theater user, and the patron id for staff" do
        { theater_a: 'EXT-COMPANY-A', theater_c: 'EXT-COMPANY-C' }.each do |key, value|
          AddressTag.create!(address: world.patron_donor_a, theater: world[key], tag_label: AddressTag::EXTERNAL_ID,
                             tag_value: value)
        end
        multi = world.user(:producer_multi)

        perform(DonorListExport, day - 1.day, day + 1.day, world.theater_a.id, multi.id, multi.theater_ids)
        perform(DonorListExport, day - 1.day, day + 1.day, world.theater_a.id, user_id(:box_office),
                multi.theater_ids)

        expect(files.first).to include('Donora', 'EXT-COMPANY-A')
        expect(files.first).not_to include('EXT-COMPANY-C')
        expect(files.last).to include('Donora', "#{world.patron_donor_a.id},#{world.patron_donor_a.id}")
        expect(files.last).not_to include('EXT-COMPANY')
        expect(files.last).not_to include('EXT-COMPANY')
      end

      it 'has the External ID of the theater exported whatever theaters the job names, or when it names none' do
        { theater_a: 'EXT-COMPANY-A', theater_c: 'EXT-COMPANY-C', theater_b: 'EXT-COMPANY-B' }.each do |key, value|
          AddressTag.create!(address: world.patron_donor_a, theater: world[key], tag_label: AddressTag::EXTERNAL_ID,
                             tag_value: value)
        end
        multi = world.user(:producer_multi)

        perform(DonorListExport, day - 1.day, day + 1.day, world.theater_a.id, multi.id)
        perform(DonorListExport, day - 1.day, day + 1.day, world.theater_a.id, multi.id,
                [world.theater_c.id, world.theater_b.id])

        expect(files.size).to eq(2)
        files.each do |file|
          expect(file).to include('Donora', 'EXT-COMPANY-A')
          expect(file).not_to include('EXT-COMPANY-C', 'EXT-COMPANY-B')
        end
      end
    end

    describe 'the production attendees export' do
      it 'covers only the productions the reporting user may read' do
        perform(ProductionAttendeeExport, [world.production_b.id, world.production_a.id], false,
                user_id(:producer_own))

        expect(files.size).to eq(1)
        expect(files.first).to include('Ticketa')
        expect(files.first).not_to include('Ticketb')
      end

      it 'builds no file when the reporting user may read none of the productions' do
        AuthorizationMatrix::PRODUCERS.each do |persona|
          perform(ProductionAttendeeExport, [foreign_show(persona).id], true, user_id(persona))
          perform(ProductionAttendeeExport, foreign_show(persona).id, true, user_id(persona))
        end
        perform(ProductionAttendeeExport, [world.production_a.id], true, AuthorizationMatrix::MISSING_ID)

        expect_nothing_built
      end

      it 'has no email for a user who may not view email in exports, whatever the job was told' do
        world.patron_order_a.update_columns(email: 'export.ticketa@example.com')
        perform(ProductionAttendeeExport, [world.production_a.id], true, user_id(:producer_own))
        perform(ProductionAttendeeExport, [world.production_a.id], true, user_id(:producer_resident_own))

        expect(files.first).not_to include('@example.com')
        expect(files.last).to include('export.ticketa@example.com')
      end

      it 'covers every production named for staff' do
        perform(ProductionAttendeeExport, [world.production_b.id, world.production_a.id], true, user_id(:box_office))

        expect(files.first).to include('Ticketa', 'Ticketb')
      end

      it "has the External ID of the production's theater for a theater user, and none for staff" do
        { theater_a: 'EXT-COMPANY-A', theater_c: 'EXT-COMPANY-C' }.each do |key, value|
          AddressTag.create!(address: world.patron_order_a, theater: world[key], tag_label: AddressTag::EXTERNAL_ID,
                             tag_value: value)
        end

        perform(ProductionAttendeeExport, [world.production_a.id], false, user_id(:producer_multi))
        AuthorizationMatrix::STAFF.each do |persona|
          perform(ProductionAttendeeExport, [world.production_a.id], false, user_id(persona))
        end

        expect(files.first).to include('EXT-COMPANY-A')
        expect(files.first).not_to include('EXT-COMPANY-C')
        files.drop(1).each { |file| expect(file).not_to include('EXT-COMPANY') }
        expect(files.size).to eq(1 + AuthorizationMatrix::STAFF.size)
      end

      it "has the External ID of the production's theater when the job names one production on its own" do
        AddressTag.create!(address: world.patron_order_a, theater: world.theater_a, tag_label: AddressTag::EXTERNAL_ID,
                           tag_value: 'EXT-COMPANY-A')

        perform(ProductionAttendeeExport, world.production_a.id, false, user_id(:producer_own))

        expect(files.size).to eq(1)
        expect(files.first).to include('EXT-COMPANY-A')
      end
    end

    describe 'the audience cohort export' do
      def cohort_arguments(persona, **changes)
        values = { target: world.production_a.id, theaters: [world.theater_a.id], segment: 'cohort', window: nil,
                   email: false }.merge(changes)
        [values[:target], values[:theaters], values[:segment], values[:window], values[:email],
         world.user(persona).theater_ids, user_id(persona)]
      end

      it 'builds the file for a cohort of an own production' do
        perform(AudienceCohortExport, *cohort_arguments(:producer_own))

        expect(files.size).to eq(1)
        expect(files.first).to include('Ticketa')
      end

      it 'builds no file for a target production, comparison theater or previous production the user may not read' do
        perform(AudienceCohortExport, *cohort_arguments(:producer_other))
        perform(AudienceCohortExport, *cohort_arguments(:producer_own, theaters: [world.theater_a.id, world.theater_b.id]))
        perform(AudienceCohortExport,
                *cohort_arguments(:producer_own, segment: "previous_production:#{world.production_b.id}"))
        perform(AudienceCohortExport, *cohort_arguments(:box_office))

        expect_nothing_built
      end

      it 'builds no file for an unknown cohort, or a facility-wide cohort for anyone but an administrator' do
        perform(AudienceCohortExport, *cohort_arguments(:producer_own, segment: 'everyone'))
        perform(AudienceCohortExport, *cohort_arguments(:producer_own, segment: 'returning_vs_comparison'))
        perform(AudienceCohortExport,
                *cohort_arguments(:producer_own, segment: 'returning_vs_building', window: 'Ever'))

        expect_nothing_built
      end

      it 'builds a facility-wide cohort for an administrator' do
        perform(AudienceCohortExport,
                *cohort_arguments(:administrator, segment: 'first_time_vs_building', window: 'Ever'))

        expect(files.size).to eq(1)
      end

      it 'has no email for a user who may not view email in exports, whatever the job was told' do
        world.patron_order_a.update_columns(email: 'export.ticketa@example.com')
        perform(AudienceCohortExport, *cohort_arguments(:producer_own, email: true))
        perform(AudienceCohortExport, *cohort_arguments(:producer_resident_own, email: true))

        expect(files.first).not_to include('@example.com')
        expect(files.last).to include('export.ticketa@example.com')
      end
    end

    describe 'the TRG production export' do
      it 'builds no file for a theater user, for their own production too' do
        AuthorizationMatrix::PRODUCERS.each do |persona|
          perform(TrgProductionAttendeeExportJob, own_show(persona).id, user_id(persona), true,
                  world.user(persona).theater_ids)
        end
        perform(TrgProductionAttendeeExportJob, AuthorizationMatrix::MISSING_ID, user_id(:administrator), true, [])

        expect_nothing_built
      end

      it 'builds the file for staff' do
        perform(TrgProductionAttendeeExportJob, world.production_a.id, user_id(:box_office), true, [])

        expect(files.size).to eq(1)
        expect(files.first).to include('Ticketa')
      end
    end
  end
end
