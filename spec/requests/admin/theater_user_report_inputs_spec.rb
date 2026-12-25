require 'rails_helper'
require Rails.root.join('spec/support/authorization_matrix')
require Rails.root.join('spec/support/request_login')

# What a theater user gets back from the report and analysis pages when the
# request names a production or theater they do not belong to, names nothing,
# or names everything: the page, the downloaded file and the queued export
# hold their own productions and theaters only. Staff get what they asked for.
RSpec.describe 'Report and analysis requests naming other productions and theaters', :authz, type: :request do
  include RequestLogin
  include AuthorizationMatrix::RequestHelpers

  # For each theater user, the theater and production suffix that is theirs
  # and one that is not.
  own = { producer_own: :a, producer_other: :b, producer_default: :default, producer_resident_own: :a,
          producer_multi: :a, producer_copro: :copro }.freeze
  foreign = { producer_own: :b, producer_other: :a, producer_default: :a, producer_resident_own: :b,
              producer_multi: :b, producer_copro: :a }.freeze

  let(:own) { own }
  let(:foreign) { foreign }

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

  def show(suffix)
    world[:"production_#{suffix}"]
  end

  # Values a form never sends for "which productions": nothing, a blank, a
  # word for all of them, and shapes that are not a list of ids.
  def no_productions
    [nil, { production_ids: [] }, { production_ids: [''] }, { production_ids: '' }, { production_ids: 'all' },
     { production_ids: %w[all] }, { production_ids: ['*'] }, { production_ids: [0] }, { production_ids: ['%'] },
     { production_ids: { id: show(:a).id } }, { production_ids: [AuthorizationMatrix::MISSING_ID] }]
  end

  def expect_nothing_of(suffix, where)
    expect(response.body).not_to include(show(suffix).name), where
    expect(response.body).not_to include("Ticket#{suffix}"), where
    expect(response.body).not_to include("Donor#{suffix}"), where
  end

  describe 'the production attendees export' do
    it 'queues nothing when no production, or a word for all of them, is named' do
      own.each_key do |persona|
        as(persona)
        no_productions.each do |report|
          post '/admin/reports/order_dump', params: { report: report }.compact

          expect(queued).to be_empty, "#{persona} #{report.inspect}"
          expect(flash[:error]).to be_present, "#{persona} #{report.inspect}"
        end
      end
    end

    it 'queues every production named for staff, in the order of the picker' do
      %i[box_office administrator].each do |persona|
        as(persona)
        post '/admin/reports/order_dump', params: { report: { production_ids: [show(:b).id, show(:a).id] } }
      end

      expect(queued.map { |job| [job[0], job[1].sort, job[2]] })
        .to eq([[ProductionAttendeeExport, [show(:a).id, show(:b).id].sort, true]] * 2)
      expect(queued.pluck(3)).to eq([world.user(:box_office).id, world.user(:administrator).id])
    end

    it 'queues nothing for staff either when no production is named' do
      as(:box_office)
      post '/admin/reports/order_dump', params: { report: { production_ids: [''] } }

      expect(queued).to be_empty
    end
  end

  describe 'the sales by performance report' do
    def sales(report, csv: false)
      post '/admin/reports/production_sales_by_performance', params: { report: report, download_csv: csv ? '1' : nil }.compact
    end

    own.each_key do |persona|
      it "downloads for #{persona} the same file whether or not another production is named with their own" do
        as(persona)
        sales({ production_ids: [show(own.fetch(persona)).id] }, csv: true)
        expect(response.media_type).to eq('text/csv')
        alone = response.body
        sales({ production_ids: [show(foreign.fetch(persona)).id, show(own.fetch(persona)).id] }, csv: true)

        expect(response.media_type).to eq('text/csv')
        expect(response.body).to eq(alone)
      end

      it "shows #{persona} nothing of a production that is not theirs, as a page or a file" do
        as(persona)
        suffix = foreign.fetch(persona)
        [{ production_ids: [show(suffix).id] }, { production_id: show(suffix).id },
         { production_ids: [show(suffix).id], production_id: show(suffix).id }].each do |report|
          [false, true].each do |csv|
            sales(report, csv: csv)

            expect(response.media_type).not_to eq('text/csv'), report.inspect
            expect(matrix_outcome.error).to include('Select at least one production'), report.inspect
            expect_nothing_of(suffix, report.inspect)
          end
        end
      end
    end

    it 'shows nothing when no production, or a word for all of them, is named' do
      as(:producer_own)
      no_productions.each do |report|
        sales(report, csv: true)

        expect(response.media_type).not_to eq('text/csv'), report.inspect
        expect(flash[:error]).to be_present, report.inspect
      end
    end

    it 'covers every production named for staff, as a page and as a file' do
      %i[box_office administrator].each do |persona|
        as(persona)
        sales({ production_ids: [show(:b).id, show(:a).id] })
        expect(response).to have_http_status(:ok), persona.to_s
        expect(response.body).to include(show(:a).name, show(:b).name), persona.to_s

        sales({ production_ids: [show(:b).id] }, csv: true)
        only_b = response.body
        sales({ production_ids: [show(:b).id, show(:a).id] }, csv: true)
        expect(response.media_type).to eq('text/csv'), persona.to_s
        expect(response.body.lines.size).to be > only_b.lines.size, persona.to_s
      end
    end
  end

  describe 'the royalty report' do
    def royalty(report, csv: false)
      post '/admin/reports/royalty_report', params: { report: report, download_csv: csv ? '1' : nil }.compact
    end

    own.each_key do |persona|
      it "is a page and a file for a production of #{persona}, and refused for one that is not theirs" do
        as(persona)
        royalty({ production_id: show(own.fetch(persona)).id })
        expect(response).to have_http_status(:ok)
        royalty({ production_id: show(own.fetch(persona)).id }, csv: true)
        expect(response.media_type).to eq('text/csv')

        [false, true].each do |csv|
          royalty({ production_id: show(foreign.fetch(persona)).id }, csv: csv)

          expect(matrix_outcome).to be_admin_denied, "csv #{csv}"
          expect(response.media_type).not_to eq('text/csv')
          expect_nothing_of(foreign.fetch(persona), "csv #{csv}")
        end
      end
    end

    it 'is not run when no production, or several, are named' do
      as(:producer_own)
      [nil, { production_id: '' }, { production_id: 'all' }, { production_id: [show(:b).id, show(:a).id] },
       { production_id: { id: show(:b).id } }, { production_ids: [show(:b).id] }].each do |report|
        royalty(report, csv: true)

        expect(response.media_type).not_to eq('text/csv'), report.inspect
        expect(response).not_to have_http_status(:ok), report.inspect
        expect_nothing_of(:b, report.inspect)
      end
    end

    it 'is a page and a file for any production for staff' do
      %i[box_office administrator].each do |persona|
        as(persona)
        royalty({ production_id: show(:b).id })
        expect(response).to have_http_status(:ok), persona.to_s
        royalty({ production_id: show(:b).id }, csv: true)
        expect(response.media_type).to eq('text/csv'), persona.to_s
      end
    end
  end

  describe 'the TRG production export' do
    it 'is queued for staff with the arguments it always had' do
      %i[box_office administrator].each do |persona|
        as(persona)
        post '/admin/reports/trg_dump', params: { report: { production_id: show(:b).id } }
      end

      expect(queued).to eq(%i[box_office administrator].map do |persona|
        [TrgProductionAttendeeExportJob, show(:b).id, world.user(persona).id, true, world.user(persona).theater_ids]
      end)
    end

    it 'is refused to a theater user for a production that is not theirs, a blank and a missing one alike' do
      own.each_key do |persona|
        as(persona)
        [show(foreign.fetch(persona)).id, '', AuthorizationMatrix::MISSING_ID].each do |id|
          post '/admin/reports/trg_dump', params: { report: { production_id: id } }

          expect(matrix_outcome).to be_admin_denied, "#{persona} #{id.inspect}"
        end
      end
      expect(queued).to be_empty
    end
  end

  describe 'the reports page' do
    before(:all) do
      @files = %i[producer_own producer_other box_office].index_with do |persona|
        FileStore.create!(worker: FileStore::REPORT, user_id: @world.user(persona).id,
                          notes: "matrix-file-#{persona}").tap do |file|
          file.datafile.attach(io: StringIO.new("#{persona}\n"), filename: "matrix-#{persona}.csv",
                               content_type: 'text/csv')
        end
      end
    end

    it 'offers a theater user their own theaters and productions only' do
      own.each_key do |persona|
        as(persona)
        get '/admin/reports'

        expect(response).to have_http_status(:ok), persona.to_s
        theaters = world.user(persona).theaters
        (AuthorizationMatrix::World::THEATERS.keys.map { |key| world[key] } - theaters).each do |other|
          expect(response.body).not_to include(other.name), "#{persona} #{other.name}"
        end
        expect_nothing_of(foreign.fetch(persona), persona.to_s)
      end
    end

    it 'lists the files the user asked for and nobody else\'s' do
      as(:producer_own)
      get '/admin/reports'

      expect(response.body).to include('matrix-file-producer_own')
      expect(response.body).not_to include('matrix-file-producer_other', 'matrix-file-box_office')
    end
  end

  describe 'the analysis pages' do
    def analysis(page, **params)
      get "/admin/analysis/#{page}", params: params
    end

    it 'run for a theater user on their own production' do
      as(:producer_own)
      analysis(:audience, target_production_id: show(:a).id, comparison_theater_ids: [theater(:a).id])
      expect(response).to have_http_status(:ok)
      expect(response.body).to include(show(:a).name)
      analysis(:ticket_revenue, target_production_id: show(:a).id)
      expect(response).to have_http_status(:ok)
      expect(response.body).to include(show(:a).name)
    end

    own.each_key do |persona|
      it "show #{persona} nothing of a production or theater that is not theirs" do
        as(persona)
        mine = show(own.fetch(persona))
        suffix = foreign.fetch(persona)
        theirs = show(suffix)
        other_theater = theater(suffix)
        requests = {
          audience: [{ target_production_id: theirs.id, comparison_theater_ids: [other_theater.id] },
                     { target_production_id: mine.id, comparison_theater_ids: [other_theater.id] },
                     { target_production_id: theirs.id, comparison_theater_ids: [mine.theater_id] }],
          ticket_revenue: [{ target_production_id: theirs.id },
                           { target_production_id: mine.id, comparison_production_id: theirs.id },
                           { target_production_id: theirs.id, comparison_production_id: mine.id }],
          rate_of_sales: [{ target_production_id: theirs.id, comparison_production_ids: [mine.id] },
                          { target_production_id: mine.id, comparison_production_ids: [theirs.id] },
                          { target_production_id: mine.id, comparison_production_ids: [theirs.id, mine.id] }],
          advance_sales: [{ theater_ids: [other_theater.id], seasons: [theirs.season, mine.season].compact },
                          { theater_ids: [other_theater.id, mine.theater_id], seasons: [''] }]
        }

        requests.each do |page, variants|
          variants.each do |params|
            analysis(page, **params)
            where = "#{page} #{params.inspect}"

            expect(response).to have_http_status(:ok), where
            expect(matrix_outcome).to be_quiet, where
            expect(response.body).not_to include(other_theater.name), where
            expect_nothing_of(suffix, where)
          end
        end
      end
    end

    it 'forward an old bookmark without widening what it names' do
      as(:producer_own)
      get '/admin/analysis', params: { analysis_type: 'audience', target_production_id: show(:b).id,
                                       comparison_theater_ids: [theater(:b).id] }
      follow_redirect!

      expect(response).to have_http_status(:ok)
      expect(response.body).not_to include(theater(:b).name)
      expect_nothing_of(:b, 'bookmark')
    end

    it 'run for an administrator on any production' do
      as(:administrator)
      analysis(:audience, target_production_id: show(:b).id, comparison_theater_ids: [theater(:b).id])
      expect(response).to have_http_status(:ok)
      expect(response.body).to include(show(:b).name)
      analysis(:ticket_revenue, target_production_id: show(:b).id, comparison_production_id: show(:a).id)
      expect(response.body).to include(show(:b).name, show(:a).name)
    end
  end

  describe 'the audience cohort export' do
    def export(**params)
      post '/admin/analysis/audience_export', params: { segment_key: 'cohort' }.merge(params)
    end

    it 'is refused to every theater user for a target production that is not theirs, blank or missing' do
      own.each do |persona, suffix|
        as(persona)
        [show(foreign.fetch(persona)).id, '', nil, 'all', AuthorizationMatrix::MISSING_ID,
         [show(foreign.fetch(persona)).id, show(suffix).id]].each do |target|
          export(target_production_id: target, comparison_theater_ids: [theater(suffix).id])

          expect(matrix_outcome).not_to be_authorized, "#{persona} #{target.inspect}"
          expect_nothing_of(foreign.fetch(persona), "#{persona} #{target.inspect}")
        end
      end
      expect(queued).to be_empty
    end

    it 'compares a user of one theater with that theater, whatever theaters the request names' do
      as(:producer_own)
      [[theater(:b).id], [], [''], %w[all], [theater(:b).id, theater(:a).id], nil].each do |theaters|
        export(target_production_id: show(:a).id, comparison_theater_ids: theaters)
      end

      expect(queued.pluck(2)).to eq([[theater(:a).id]] * 6)
    end

    it 'keeps only the comparison theaters a user of several theaters belongs to' do
      as(:producer_multi)
      export(target_production_id: show(:a).id, comparison_theater_ids: [theater(:b).id, world.default_theater.id])
      export(target_production_id: show(:a).id,
             comparison_theater_ids: [theater(:c).id, theater(:b).id, theater(:a).id])

      expect(queued.pluck(2).map(&:sort)).to eq([[], [theater(:a).id, theater(:c).id].sort])
    end

    it 'is queued for an administrator with every theater named, and refused to box office staff' do
      as(:administrator)
      export(target_production_id: show(:b).id, comparison_theater_ids: [theater(:b).id, theater(:a).id])
      as(:box_office)
      export(target_production_id: show(:b).id, comparison_theater_ids: [theater(:b).id])

      expect(matrix_outcome).to be_admin_denied
      expect(queued.size).to eq(1)
      expect(queued.first[0..5]).to eq([AudienceCohortExport, show(:b).id, [theater(:a).id, theater(:b).id].sort,
                                        'cohort', nil, true])
    end
  end

  # The jobs as a worker runs them. What a job may build is worked out when
  # it runs, so an export queued before a user left a theater builds nothing.
  describe 'a queued export, when it runs' do
    let(:files) { [] }
    let(:jobs) { [ProductionAttendeeExport, DonorListExport, AudienceCohortExport, TrgProductionAttendeeExportJob] }

    before do
      allow_any_instance_of(Report).to receive(:write_file_data) { |_report, _path, _store, csv| files << csv }
      jobs.each { |job| allow(job).to receive(:notify_user_on_completion) }
    end

    def perform(job, *arguments)
      job.perform(*JSON.parse(arguments.to_json))
    end

    def run_queued
      queued.each { |job, *arguments| perform(job, *arguments) }
    end

    def expect_nothing_built
      expect(files).to be_empty
      jobs.each { |job| expect(job).not_to have_received(:notify_user_on_completion) }
    end

    it 'builds nothing once the user no longer belongs to the theater it was queued for' do
      as(:producer_own)
      post '/admin/reports/order_dump', params: { report: { production_ids: [show(:a).id] } }
      post '/admin/reports/donation_dump',
           params: { theater_id: theater(:a).id, starting_date_donor: (day - 1.day).iso8601,
                     ending_date_donor: (day + 1.day).iso8601 }
      post '/admin/analysis/audience_export',
           params: { target_production_id: show(:a).id, comparison_theater_ids: [theater(:a).id], segment_key: 'cohort' }
      expect(queued.pluck(0)).to eq([ProductionAttendeeExport, DonorListExport, AudienceCohortExport])

      User.find(world.user(:producer_own).id).update!(theaters: [theater(:b)])
      run_queued

      expect_nothing_built
    end

    it 'builds nothing for a user who is no longer active staff of the kind the export needs' do
      as(:box_office)
      post '/admin/reports/trg_dump', params: { report: { production_id: show(:a).id } }
      expect(queued.size).to eq(1)

      user = User.find(world.user(:box_office).id)
      user.update_columns(is_box_office_user: false, is_administrator: false)
      user.theaters = [theater(:a)]
      run_queued

      expect_nothing_built
    end

    it 'builds the donation file from the named theater alone' do
      perform(DonorListExport, day - 1.day, day + 1.day, world.default_theater.id, world.user(:producer_default).id,
              world.user(:producer_default).theater_ids)

      expect(files.size).to eq(1)
      expect(files.first).to include('Donordefault')
      expect(files.first).not_to include('Donora', 'Donorb', 'Ticket')
    end

    it 'builds no production attendees file from ids that name no production' do
      [nil, [], '', 'all', %w[all], [nil], 0].each do |ids|
        perform(ProductionAttendeeExport, ids, true, world.user(:producer_own).id)
        perform(ProductionAttendeeExport, ids, true, world.user(:administrator).id)
      end

      expect_nothing_built
    end

    it 'builds the cohort file of the target production alone' do
      perform(AudienceCohortExport, show(:a).id, [theater(:a).id], 'cohort', nil, true,
              world.user(:producer_multi).theater_ids, world.user(:producer_multi).id)

      expect(files.size).to eq(1)
      expect(files.first).to include('Ticketa')
      expect(files.first).not_to include('Ticketb', 'Ticketdefault', 'Donor')
    end

    it 'builds no cohort file for ids that name no production or theater' do
      user = world.user(:producer_own)
      [[nil, [theater(:a).id]], ['all', [theater(:a).id]], [show(:a).id, %w[all]], [show(:a).id, [0]]].each do |target, theaters|
        perform(AudienceCohortExport, target, theaters, 'cohort', nil, true, user.theater_ids, user.id)
      end

      expect_nothing_built
    end
  end
end
