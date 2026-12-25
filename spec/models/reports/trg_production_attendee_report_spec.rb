require 'rails_helper'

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
end
