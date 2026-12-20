require 'rails_helper'

RSpec.describe LglDonorImport do
  let(:user) { User.create!(email: 'importer@example.com', password: 'sekritsekrit') }
  let(:header) { 'External constituent ID,First Name,TG Tier Last Fiscal,TG Tier This Fiscal' }

  def filestore_for(csv, filename: 'LGL donors.csv')
    file_store = FileStore.new(user: user, worker: FileStore::IMPORT, format: FileStore::DONATION_LEVELS_IMPORT_FORMAT,
                               notes: 'Donor levels import')
    file_store.datafile.attach(io: StringIO.new(csv), filename: filename, content_type: 'text/csv')
    file_store.save!
    file_store
  end

  def run(*rows, head: header, filename: 'LGL donors.csv')
    file_store = filestore_for(([head] + rows).join("\n") + "\n", filename: filename)
    described_class.perform(file_store.id)
    file_store.reload
  end

  def result_file
    FileStore.where(worker: FileStore::REPORT).order(:id).last
  end

  def result_rows
    CSV.parse(result_file.datafile.download, headers: true)
  end

  def tiers(address)
    address.reload.values_at(:donor_tier_for_last_fiscal_year, :donor_tier_for_current_fiscal_year)
  end

  it 'updates both tiers on the customer named by External constituent ID' do
    address = FactoryBot.create(:address)

    notes = run("#{address.id},Ann,Gold,Silver").notes

    expect(tiers(address)).to eq(%w[Gold Silver])
    expect(notes).to eq('Donor levels: 1 rows; updated 1, unchanged 0, cleared 0, matched by LGL ID 0, no id 0, ' \
                        'organisations (not synced) 0, errors 0; sent 0 to LGL matching; ' \
                        "spouses given their partner's level: updated 0, unchanged 0; cleared 0 absent customers")
  end

  it 'finds headers whatever their case, spacing or byte-order mark' do
    address = FactoryBot.create(:address)

    run("#{address.id},Gold, Silver ", head: "﻿ external CONSTITUENT id ,tg tier last fiscal,TG TIER THIS FISCAL")

    expect(tiers(address)).to eq(%w[Gold Silver])
  end

  it 'fails on a missing column and clears nothing' do
    donor = FactoryBot.create(:address, donor_tier_for_current_fiscal_year: 'Gold')
    file_store = filestore_for("External constituent ID,TG Tier Last Fiscal\n1,Gold\n")

    expect { described_class.perform(file_store.id) }.to raise_error(ArgumentError, /TG Tier This Fiscal/)
    expect(file_store.reload.notes).to eq('Error: Missing required column: TG Tier This Fiscal')
    expect(tiers(donor)).to eq([nil, 'Gold'])
  end

  it 'names every missing column and clears nothing when two are missing' do
    donor = FactoryBot.create(:address, donor_tier_for_last_fiscal_year: 'Silver',
                                        donor_tier_for_current_fiscal_year: 'Gold')
    file_store = filestore_for("External constituent ID,First Name\n#{donor.id},Ann\n")

    expect { described_class.perform(file_store.id) }
      .to raise_error(ArgumentError, 'Missing required columns: TG Tier Last Fiscal, TG Tier This Fiscal')
    expect(file_store.reload.notes)
      .to eq('Error: Missing required columns: TG Tier Last Fiscal, TG Tier This Fiscal')
    expect(tiers(donor)).to eq(%w[Silver Gold])
    expect(FileStore.where(worker: FileStore::REPORT)).to be_empty
  end

  it 'leaves an unchanged customer untouched' do
    address = FactoryBot.create(:address, donor_tier_for_last_fiscal_year: 'Gold',
                                          donor_tier_for_current_fiscal_year: 'Silver')
    address.update_columns(updated_at: 3.days.ago)
    stamp = address.reload.updated_at

    notes = run("#{address.id},Ann,Gold,Silver").notes

    expect(address.reload.updated_at).to eq(stamp)
    expect(notes).to include('unchanged 1')
  end

  it 'clears both tiers when the row has blank cells' do
    address = FactoryBot.create(:address, donor_tier_for_last_fiscal_year: 'Gold',
                                          donor_tier_for_current_fiscal_year: 'Silver')

    notes = run("#{address.id},Ann,,").notes

    expect(tiers(address)).to eq([nil, nil])
    expect(notes).to include('cleared 1,')
  end

  it 'clears customers missing from the file, tagged or not, and leaves the listed ones alone' do
    listed = FactoryBot.create(:address, donor_tier_for_current_fiscal_year: 'Gold')
    absent = FactoryBot.create(:address, donor_tier_for_last_fiscal_year: 'Bronze')
    tagged = FactoryBot.create(:address, donor_tier_for_current_fiscal_year: 'Silver')
    tagged.address_tags.create!(tag_label: AddressTag::LGL_ID, tag_value: '777', theater_id: tagged_theater.id)

    notes = run("#{listed.id},Ann,,Gold").notes

    expect(tiers(listed)).to eq([nil, 'Gold'])
    expect(tiers(absent)).to eq([nil, nil])
    expect(tiers(tagged)).to eq([nil, nil])
    expect(notes).to end_with('cleared 2 absent customers')
  end

  it 'lists only bad, unmatched and placeholder ids in the result file, headers intact' do
    placeholder = FactoryBot.create(:address, placeholder: true)

    notes = run(',Blank,Gold,', 'abc,Bad,Gold,', '999999999,Gone,Gold,', "#{placeholder.id},Ph,Gold,").notes

    expect(result_rows.headers).to eq(header.split(',') + ['Error'])
    expect(result_rows.map { |r| [r['First Name'], r['Error']] }).to eq(
      [['Bad', 'External constituent ID is not a number'],
       ['Gone', 'No customer with this External constituent ID'],
       ['Ph', 'No customer with this External constituent ID']]
    )
    expect(notes).to include('cleared 0, matched by LGL ID 0, no id 1, organisations (not synced) 0, errors 3;')
    expect(tiers(placeholder)).to eq([nil, nil])
  end

  it 'reports a row that fails to save and carries on' do
    broken = FactoryBot.create(:address)
    good = FactoryBot.create(:address)
    allow_any_instance_of(Address).to receive(:update!).and_wrap_original do |original, *args|
      raise ActiveRecord::RecordInvalid, original.receiver if original.receiver.id == broken.id

      original.call(*args)
    end

    notes = run("#{broken.id},Broken,Gold,", "#{good.id},Good,Gold,").notes

    expect(result_rows.first['Error']).to start_with('ActiveRecord::RecordInvalid')
    expect(tiers(good)).to eq(['Gold', nil])
    expect(notes).to include('updated 1', 'errors 1')
  end

  it 'never creates customers' do
    expect { run('999999999,Nobody,Gold,Gold', ',New,Gold,Gold') }.not_to(change(Address, :count))
  end

  it 'creates no result file when no row has an error' do
    address = FactoryBot.create(:address)

    expect { run("#{address.id},Ann,Gold,", ',Org,Gold,') }
      .not_to(change { FileStore.where(worker: FileStore::REPORT).count })
  end

  it 'names the result file after the upload' do
    run('999999999,Gone,Gold,', filename: 'LGL donors (Oct).csv')

    expect(result_file.file_name).to eq('donor_import_results_LGL_donors_Oct.csv')
    expect(result_rows['First Name']).to eq(['Gone'])
  end

  describe 'matching by LGL Constituent ID' do
    let(:lgl_header) { 'External constituent ID,LGL Constituent ID,First Name,TG Tier Last Fiscal,TG Tier This Fiscal' }

    def tag(address, lgl_id = '900050')
      address.address_tags.create!(tag_label: AddressTag::LGL_ID, tag_value: lgl_id, theater_id: house.id)
      address
    end

    def house
      @house ||= Theater.default_theater || FactoryBot.create(:theater, theater_class: Theater::DEFAULT)
    end

    it 'applies the tiers to the one customer tagged with the LGL id when the External constituent ID is blank' do
      address = tag(FactoryBot.create(:address))

      notes = run(',900050,Ann,Gold,Silver', head: lgl_header).notes

      expect(tiers(address)).to eq(%w[Gold Silver])
      expect(notes).to include('updated 1,', 'matched by LGL ID 1, no id 0, organisations (not synced) 0, errors 0;', 'cleared 0 absent customers')
      expect(FileStore.where(worker: FileStore::REPORT)).to be_empty
    end

    it 'reports an LGL id tagged on several customers and changes neither' do
      first = tag(FactoryBot.create(:address))
      second = tag(FactoryBot.create(:address))

      notes = run(',900050,Twin,Gold,Silver', head: lgl_header).notes

      expect([tiers(first), tiers(second)]).to eq([[nil, nil], [nil, nil]])
      expect(result_rows.pluck('Error'))
        .to eq(["LGL Constituent ID is on customers #{first.id}, #{second.id}: merge them"])
      expect(notes).to include('matched by LGL ID 0, no id 0, organisations (not synced) 0, errors 1;')
    end

    it 'skips a row whose LGL id is on no customer without an error' do
      notes = run(',900050,Example Foundation,Gold,Gold', head: lgl_header).notes

      expect(notes).to include('matched by LGL ID 0, no id 1, organisations (not synced) 0, errors 0;')
      expect(FileStore.where(worker: FileStore::REPORT)).to be_empty
    end

    it 'skips a row whose LGL id is not a number' do
      address = tag(FactoryBot.create(:address))

      notes = run(',abc,Ann,Gold,Gold', head: lgl_header).notes

      expect(tiers(address)).to eq([nil, nil])
      expect(notes).to include('no id 1, organisations (not synced) 0, errors 0;')
    end

    it 'falls back to the LGL id when the External constituent ID matches no customer' do
      address = tag(FactoryBot.create(:address))

      notes = run('999999999,900050,Moved,Gold,Silver', head: lgl_header).notes

      expect(tiers(address)).to eq(%w[Gold Silver])
      expect(notes).to include('updated 1,', 'matched by LGL ID 1, no id 0, organisations (not synced) 0, errors 0;')
      expect(FileStore.where(worker: FileStore::REPORT)).to be_empty
    end

    it 'reports an unmatched External constituent ID whose LGL id is on no customer' do
      notes = run('999999999,900050,Gone,Gold,Gold', head: lgl_header).notes

      expect(result_rows.pluck('Error')).to eq(['No customer with this External constituent ID'])
      expect(notes).to include('matched by LGL ID 0, no id 0, organisations (not synced) 0, errors 1;')
    end

    it 'reports an unmatched External constituent ID whose LGL id is on several customers' do
      first = tag(FactoryBot.create(:address))
      second = tag(FactoryBot.create(:address))

      notes = run('999999999,900050,Twin,Gold,Silver', head: lgl_header).notes

      expect([tiers(first), tiers(second)]).to eq([[nil, nil], [nil, nil]])
      expect(result_rows.pluck('Error'))
        .to eq(["LGL Constituent ID is on customers #{first.id}, #{second.id}: merge them"])
      expect(notes).to include('matched by LGL ID 0, no id 0, organisations (not synced) 0, errors 1;')
    end

    it 'does not fall back to the LGL id when the External constituent ID is not a number' do
      address = tag(FactoryBot.create(:address))

      notes = run('abc,900050,Bad,Gold,Gold', head: lgl_header).notes

      expect(tiers(address)).to eq([nil, nil])
      expect(result_rows.pluck('Error')).to eq(['External constituent ID is not a number'])
      expect(notes).to include('matched by LGL ID 0, no id 0, organisations (not synced) 0, errors 1;')
    end

    it 'does not match a placeholder customer tagged with the LGL id' do
      placeholder = tag(FactoryBot.create(:address, placeholder: true))

      notes = run(',900050,Ph,Gold,Gold', head: lgl_header).notes

      expect(tiers(placeholder)).to eq([nil, nil])
      expect(notes).to include('matched by LGL ID 0, no id 1, organisations (not synced) 0, errors 0;')
    end

    it 'counts LGL-id matches in the completion email' do
      tag(FactoryBot.create(:address))

      run(',900050,Ann,Gold,', head: lgl_header)

      expect(ActionMailer::Base.deliveries.last.body.encoded).to include('Rows matched by LGL Constituent ID: 1')
    end

    describe 'an LGL id waiting on an LGL Review merge' do
      def review(address, lgl_id = '900050')
        reason = "#{Lgl::ConstituentReplicator.several_matches_prefix(lgl_id)} named Pat Twin by email: " \
                 'merge them in Stagemgr, then Re-sync'
        address.address_tags.create!(tag_label: AddressTag::LGL_REVIEW, tag_value: reason, theater_id: house.id)
        address
      end

      let!(:first) { review(FactoryBot.create(:address)) }
      let!(:second) { review(FactoryBot.create(:address)) }
      let(:review_error) do
        "LGL Review: LGL constituent 900050 matches customers #{first.id} and #{second.id}: " \
          'merge them in Stagemgr, then Re-sync'
      end

      it 'names the customers to merge in an error row when the External constituent ID is blank' do
        notes = run(',900050,Twin,Gold,Silver', head: lgl_header).notes

        expect(result_rows.pluck('Error')).to eq([review_error])
        expect([tiers(first), tiers(second)]).to eq([[nil, nil], [nil, nil]])
        expect(notes).to include('no id 0, organisations (not synced) 0, errors 1;')
      end

      it 'names the customers to merge when the External constituent ID matches no customer' do
        notes = run('999999999,900050,Twin,Gold,Silver', head: lgl_header).notes

        expect(result_rows.pluck('Error')).to eq([review_error])
        expect(notes).to include('no id 0, organisations (not synced) 0, errors 1;')
      end

      it 'counts the row as an update error in the completion email' do
        run(',900050,Twin,Gold,Silver', head: lgl_header)

        expect(ActionMailer::Base.deliveries.last.body.encoded).to include('Update errors: 1')
      end
    end

    describe 'sending unplaced rows to LGL matching' do
      # A client whose listing has no spouses, so these examples take the
      # normal (not failed) spouse pass.
      let(:lgl_client) { instance_double(Lgl::Client, constituents_with_relationships: []) }

      before do
        allow(Lgl).to receive_messages(enabled?: true, client: lgl_client)
        allow(Resque).to receive(:enqueue)
        allow(Resque).to receive(:enqueue_in)
      end

      it 'enqueues one link-only match job with the LGL ids of blank and unmatched rows, without repeats' do
        notes = run(',900050,Org,Gold,', '999999999,900051,Gone,Gold,', ',900050,Again,Gold,', head: lgl_header).notes

        expect(Resque).to have_received(:enqueue)
          .with(LglBackfillLinks, LglBackfillLinks::MATCH_MODE, %w[900050 900051]).once
        expect(notes).to include('sent 2 to LGL matching;')
        expect(notes).not_to include('spouse levels not checked')
        expect(ActionMailer::Base.deliveries.last.body.encoded)
          .to include('Unlinked LGL constituents sent to LGL matching: 2')
      end

      it 'sends no row placed by tag, tagged on several customers, with a bad id or waiting on a review' do
        tag(FactoryBot.create(:address), '900060')
        tag(FactoryBot.create(:address), '900061')
        tag(FactoryBot.create(:address), '900061')
        reason = "#{Lgl::ConstituentReplicator.several_matches_prefix('900063')} by email: merge them"
        FactoryBot.create(:address).address_tags.create!(tag_label: AddressTag::LGL_REVIEW, tag_value: reason,
                                                         theater_id: house.id)

        notes = run(',900060,Tagged,Gold,', ',900061,Twin,Gold,', 'abc,900062,Bad,Gold,', ',900063,Review,Gold,',
                    ',,Nothing,Gold,', head: lgl_header).notes

        expect(Resque).not_to have_received(:enqueue).with(LglBackfillLinks, any_args)
        expect(notes).to include('sent 0 to LGL matching;')
      end

      describe 'a known organisation' do
        before { Lgl::KnownOrganisations.add(%w[900070]) }

        it 'counts a blank-id row with a known organisation LGL id as an organisation and does not send it' do
          notes = run(',900070,Example Foundation,Gold,', ',900050,Person,Gold,', head: lgl_header).notes

          expect(Resque).to have_received(:enqueue).with(LglBackfillLinks, LglBackfillLinks::MATCH_MODE, %w[900050]).once
          expect(notes).to include('no id 1, organisations (not synced) 1, errors 0; sent 1 to LGL matching;')
          expect(ActionMailer::Base.deliveries.last.body.encoded).to include('Organisations (not synced): 1')
        end

        it 'still imports a row with an External constituent ID whose LGL id is a known organisation' do
          address = FactoryBot.create(:address)

          notes = run("#{address.id},900070,Ann,Gold,Silver", head: lgl_header).notes

          expect(tiers(address)).to eq(%w[Gold Silver])
          expect(notes).to include('updated 1,', 'no id 0, organisations (not synced) 0, errors 0;')
        end
      end

      it 'sends nothing when LGL is disabled' do
        allow(Lgl).to receive(:enabled?).and_return(false)

        notes = run(',900050,Org,Gold,', head: lgl_header).notes

        expect(Resque).not_to have_received(:enqueue).with(LglBackfillLinks, any_args)
        expect(notes).to include('no id 1, organisations (not synced) 0, errors 0; sent 0 to LGL matching;')
      end

      describe 'the donors with no customer list' do
        before do
          Lgl::UnplacedDonors.replace([{ lgl_id: '900099', name: 'Pat Earlier', outcome: :no_contact,
                                         recorded_at: Time.zone.local(2026, 12, 1, 14, 30) }])
        end

        it 'is emptied by an import with nothing to send to matching' do
          address = FactoryBot.create(:address)

          run("#{address.id},,Ann,Gold,Silver", head: lgl_header)

          expect(Lgl::UnplacedDonors.all).to eq([])
        end

        it 'is left for the match job by an import that sends ids to matching' do
          run(',900050,Person,Gold,', head: lgl_header)

          expect(Resque).to have_received(:enqueue).with(LglBackfillLinks, LglBackfillLinks::MATCH_MODE, %w[900050])
          expect(Lgl::UnplacedDonors.all.map(&:lgl_id)).to eq(%w[900099])
        end

        it 'is left alone when LGL is disabled' do
          allow(Lgl).to receive(:enabled?).and_return(false)
          address = FactoryBot.create(:address)

          run("#{address.id},,Ann,Gold,Silver", head: lgl_header)

          expect(Lgl::UnplacedDonors.all.map(&:lgl_id)).to eq(%w[900099])
        end
      end

      it 'still finishes the import, sending 0, when the enqueue fails' do
        allow(Resque).to receive(:enqueue).with(LglBackfillLinks, any_args).and_raise(Redis::CannotConnectError)
        allow(Rails.logger).to receive(:error)

        notes = run(',900050,Org,Gold,', head: lgl_header).notes

        expect(notes).to include('sent 0 to LGL matching;')
        expect(Rails.logger).to have_received(:error).with(/could not send 1 LGL ids to matching/)
      end
    end

    describe "giving linked spouses the donor's level" do
      let(:listing) { [] }
      let(:lgl_client) { instance_double(Lgl::Client, constituents_with_relationships: listing) }

      before do
        allow(Lgl).to receive_messages(enabled?: true, client: lgl_client)
        allow(Resque).to receive(:enqueue)
        allow(Resque).to receive(:enqueue_in)
      end

      def constituent(id, spouse_id = nil, external: nil, is_org: false)
        relationships = []
        if spouse_id
          relationships << { 'id' => 1, 'relationship_type_id' => 97, 'constituent_id' => id.to_i,
                             'related_constituent_id' => spouse_id.to_i, 'name' => 'Spouse/Partner' }
        end
        listing << { 'id' => id.to_i, 'external_constituent_id' => external, 'is_org' => is_org,
                     'relationships' => relationships }
      end

      it "gives a tagged spouse not in the file the donor's tiers and does not clear them as absent" do
        donor = tag(FactoryBot.create(:address), '900050')
        spouse = tag(FactoryBot.create(:address), '900051')
        constituent('900050', '900051')
        constituent('900051', '900050')

        notes = run("#{donor.id},900050,Abe,Gold,Silver", head: lgl_header).notes

        expect(tiers(spouse)).to eq(%w[Gold Silver])
        expect(tiers(donor)).to eq(%w[Gold Silver])
        expect(notes).to end_with("spouses given their partner's level: updated 1, unchanged 0; " \
                                  'cleared 0 absent customers')
      end

      it 'leaves a spouse with their own row on their own tiers' do
        donor = tag(FactoryBot.create(:address), '900050')
        spouse = tag(FactoryBot.create(:address), '900051')
        constituent('900050', '900051')
        constituent('900051', '900050')

        notes = run("#{donor.id},900050,Abe,Gold,Gold", "#{spouse.id},900051,Candice,Bronze,Bronze",
                    head: lgl_header).notes

        expect(tiers(donor)).to eq(%w[Gold Gold])
        expect(tiers(spouse)).to eq(%w[Bronze Bronze])
        expect(notes).to include("spouses given their partner's level: updated 0, unchanged 0;")
      end

      it 'clears the inherited tiers of a spouse whose donor is no longer in the file' do
        other = FactoryBot.create(:address)
        spouse = tag(FactoryBot.create(:address, donor_tier_for_last_fiscal_year: 'Gold',
                                                 donor_tier_for_current_fiscal_year: 'Silver'), '900051')
        constituent('900050', '900051')

        notes = run("#{other.id},,Ann,Gold,", head: lgl_header).notes

        expect(tiers(spouse)).to eq([nil, nil])
        expect(notes).to end_with('cleared 1 absent customers')
      end

      it 'sends a spouse with no customer to matching with the unplaced donor rows' do
        donor = tag(FactoryBot.create(:address), '900050')
        constituent('900050', '900051')
        constituent('900051', '900050')

        notes = run("#{donor.id},900050,Abe,Gold,", ',900060,Pat,Silver,', head: lgl_header).notes

        expect(Resque).to have_received(:enqueue)
          .with(LglBackfillLinks, LglBackfillLinks::MATCH_MODE, match_array(%w[900060 900051])).once
        expect(notes).to include('sent 2 to LGL matching;')
      end

      it 'never creates a customer for a donor or spouse' do
        donor = tag(FactoryBot.create(:address), '900050')
        constituent('900050', '900051')
        constituent('900051', '900050')
        constituent('900060', '900061')

        expect { run("#{donor.id},900050,Abe,Gold,", ',900060,Pat,Silver,', head: lgl_header) }
          .not_to change(Address, :count)
      end

      it 'still completes but clears no absent customer when the spouse pass hits an LGL error' do
        allow(lgl_client).to receive(:constituents_with_relationships).and_raise(Lgl::Error, 'rate limited')
        allow(Rails.logger).to receive(:error)
        donor = tag(FactoryBot.create(:address), '900050')
        absent = FactoryBot.create(:address, donor_tier_for_current_fiscal_year: 'Bronze')

        notes = run("#{donor.id},900050,Abe,Gold,Silver", head: lgl_header).notes

        expect(tiers(donor)).to eq(%w[Gold Silver])
        expect(tiers(absent)).to eq([nil, 'Bronze'])
        expect(notes).to end_with('sent 0 to LGL matching; ' \
                                  'spouse levels not checked: LGL error; absent customers were not cleared')
        body = ActionMailer::Base.deliveries.last.body.encoded
        expect(body).to include('Spouse levels not checked: LGL error; absent customers were not cleared')
        expect(body).not_to include('Customers cleared because they were not in the file')
      end

      it 'counts spouses in the completion email' do
        donor = tag(FactoryBot.create(:address), '900050')
        tag(FactoryBot.create(:address), '900051')
        constituent('900050', '900051')

        run("#{donor.id},900050,Abe,Gold,Silver", head: lgl_header)

        expect(ActionMailer::Base.deliveries.last.body.encoded)
          .to include("Spouses given their partner's donor level: 1")
      end
    end

    it 'skips the spouse pass and clears absent customers as before when LGL is disabled' do
      allow(Lgl).to receive(:client)
      donor = tag(FactoryBot.create(:address), '900050')
      absent = tag(FactoryBot.create(:address, donor_tier_for_current_fiscal_year: 'Bronze'), '900051')

      notes = run("#{donor.id},900050,Abe,Gold,Silver", head: lgl_header).notes

      expect(Lgl).not_to have_received(:client)
      expect(tiers(absent)).to eq([nil, nil])
      expect(notes).to end_with("spouses given their partner's level: updated 0, unchanged 0; " \
                                'cleared 1 absent customers')
    end
  end

  describe 'completion email' do
    def last_mail
      ActionMailer::Base.deliveries.last
    end

    it 'emails the uploader the headline counts and attaches the error rows' do
      address = FactoryBot.create(:address)

      expect { run("#{address.id},Ann,Gold,", '999999999,Gone,Gold,', ',Org,Gold,', filename: 'LGL donors.csv') }
        .to change { ActionMailer::Base.deliveries.size }.by(1)

      body = last_mail.body.encoded
      expect(last_mail.to).to eq([user.email])
      expect(last_mail.subject).to eq('Donor levels import complete')
      expect(body).to include('LGL donors.csv', 'Constituents in file: 3', 'Customer records updated: 1',
                              'Update errors: 1', 'Rows without an External constituent ID: 1')
      expect(last_mail.attachments.map(&:filename)).to eq(['donor_import_results_LGL_donors.csv'])
    end

    it 'still emails, with nothing attached, when no row has an error' do
      address = FactoryBot.create(:address)

      expect { run("#{address.id},Ann,Gold,", ',Org,Gold,') }.to change { ActionMailer::Base.deliveries.size }.by(1)

      expect(last_mail.attachments).to be_empty
      expect(last_mail.body.encoded).to include('No rows had errors', 'Update errors: 0')
    end

    it 'sends nothing when every row was unchanged and nothing else happened' do
      address = FactoryBot.create(:address, donor_tier_for_last_fiscal_year: 'Gold')

      expect { run("#{address.id},Ann,Gold,") }.not_to(change { ActionMailer::Base.deliveries.size })
    end

    it 'emails when the only news is a customer cleared for being absent from the file' do
      present = FactoryBot.create(:address, donor_tier_for_last_fiscal_year: 'Gold')
      FactoryBot.create(:address, donor_tier_for_last_fiscal_year: 'Silver')

      expect { run("#{present.id},Ann,Gold,") }.to change { ActionMailer::Base.deliveries.size }.by(1)
      expect(last_mail.body.encoded).to include('Customers cleared because they were not in the file: 1')
    end

    it 'counts unchanged spouses as no news and a newly levelled spouse as news' do
      expect(described_class.worth_reporting?(Hash.new(0).merge(rows: 9, unchanged: 9, spouse_unchanged: 4))).to be false
      expect(described_class.worth_reporting?(Hash.new(0).merge(rows: 9, unchanged: 9, spouse_updated: 1))).to be true
      expect(described_class.worth_reporting?(Hash.new(0).merge(rows: 9, unchanged: 8, in_review: 1))).to be true
      expect(described_class.worth_reporting?(Hash.new(0).merge(rows: 9, unchanged: 9, spouses_not_checked: 1))).to be true
    end

    it 'sends nothing and does not raise when the upload has no user' do
      address = FactoryBot.create(:address)
      file_store = filestore_for("#{header}\n#{address.id},Ann,Gold,\n")
      file_store.update_columns(user_id: nil)

      expect { described_class.perform(file_store.id) }.not_to(change { ActionMailer::Base.deliveries.size })
      expect(tiers(address)).to eq(['Gold', nil])
    end
  end

  context 'with LGL sync enabled' do
    before do
      Lgl.configure('secret-key')
      Lgl.read_write!
      allow(Resque).to receive(:enqueue)
      allow(Resque).to receive(:enqueue_in)
    end

    after { Lgl.disable }

    it 'queues no LGL sync for a tagged customer' do
      address = FactoryBot.create(:address, donor_tier_for_last_fiscal_year: 'Gold')
      address.address_tags.create!(tag_label: AddressTag::LGL_ID, tag_value: '555', theater_id: tagged_theater.id)

      run("#{address.id},Ann,,Platinum")

      expect(tiers(address)).to eq([nil, 'Platinum'])
      expect(Resque).not_to have_received(:enqueue).with(LglSyncAddressJob, any_args)
      expect(Resque).not_to have_received(:enqueue_in).with(anything, LglSyncAddressJob, any_args)
    end
  end

  def tagged_theater
    @tagged_theater ||= Theater.default_theater || FactoryBot.create(:theater)
  end
end
