require 'rails_helper'
require Rails.root.join('spec/support/shared_examples/email_opt_in_report')

# The TRG list of one production. ClientPatronID is the External ID the
# production's theater keeps for the patron, in a theater user's file only;
# StagemgrPatronID is on every row.
RSpec.describe TrgProductionAttendeeReport, type: :model do
  let(:theater) { FactoryBot.create(:theater) }
  let(:other_theater) { FactoryBot.create(:theater) }
  let(:production) { FactoryBot.create(:production, theater: theater, name: 'Gravity') }
  let(:performance) { FactoryBot.create(:performance, production: production) }
  let!(:order) do
    FactoryBot.create(:ticket_order, :for_a_single_ticket, :paid_with_credit_card, performance: performance)
  end

  before do
    { theater => 'EXT-PRODUCING', other_theater => 'EXT-OTHER' }.each do |tag_theater, value|
      AddressTag.create!(address: order.address, theater: tag_theater, tag_label: AddressTag::EXTERNAL_ID,
                         tag_value: value)
    end
  end

  def rows(user, theater_ids: [theater.id, other_theater.id])
    report = described_class.new(production, user&.id, false, theater_ids: theater_ids)
    allow(report).to receive(:save_report_to_filestore)
    report.create
    report.data.values.flatten
  end

  it "has the External ID of the production's theater for a user of several theaters" do
    user = FactoryBot.create(:user, :producer, theaters: [other_theater, theater])

    found = rows(user)

    expect(found).not_to be_empty
    expect(found.pluck(:ClientPatronID).uniq).to eq(['EXT-PRODUCING'])
    expect(found.pluck(:StagemgrPatronID).uniq).to eq([order.address.id])
  end

  it "has the production's theater's External ID whatever theaters the report was given" do
    user = FactoryBot.create(:user, :producer, theaters: [other_theater, theater])

    [[], [other_theater.id], [theater.id.to_s]].each do |theater_ids|
      expect(rows(user, theater_ids: theater_ids).pluck(:ClientPatronID).uniq).to eq(['EXT-PRODUCING']), theater_ids.inspect
    end
  end

  it 'has no External ID for a theater user who does not belong to the production\'s theater' do
    user = FactoryBot.create(:user, :producer, theaters: [other_theater])

    expect(rows(user).pluck(:ClientPatronID).uniq).to eq([''])
  end

  it 'has the stagemgr patron id in both id columns for staff' do
    [FactoryBot.create(:user, :box_office, theaters: [theater]), FactoryBot.create(:admin_user)].each do |user|
      found = rows(user)

      expect(found).not_to be_empty
      expect(found.pluck(:ClientPatronID).uniq).to eq([order.address.id])
      expect(found.pluck(:StagemgrPatronID).uniq).to eq([order.address.id])
    end
  end

  it 'has no External ID with no reporting user, and the patron id on every row' do
    found = rows(nil)

    expect(found).not_to be_empty
    expect(found.pluck(:ClientPatronID).uniq).to eq([''])
    expect(found.pluck(:StagemgrPatronID).uniq).to eq([order.address.id])
  end

  it_behaves_like 'a report that goes on without MyEmma' do
    let(:report) { described_class.new(production, reporting_user.id, false) }
    let(:opted_in_column) { nil } # the TRG format has no such column
    let(:email_column) { 'Email' }
    let(:report_notes) { 'Report' }
  end

  context 'when the file carries every email' do
    let(:file) { described_class.new(production, FactoryBot.create(:admin_user).id, true).create }

    it 'does not look up who opted in, and carries no notice' do
      allow(EmailListAttendees).to receive(:for_productions)
        .and_return(EmailListAttendees.new(unreadable_group_ids: ['33']))

      expect(file).to be_a(FileStore).and be_persisted
      expect(file.opt_ins_notice).to be_nil
      expect(CSV.parse(file.datafile.download, headers: true).pluck('Email').uniq)
        .to eq([order.address.email])
      expect(EmailListAttendees).not_to have_received(:for_productions)
    end
  end
end
