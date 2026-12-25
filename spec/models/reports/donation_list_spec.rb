require 'rails_helper'

# The donation export lists the donors of one theater. Patron email is in the
# file only for a reporting user who may view email in exports.
RSpec.describe DonationList do
  let(:house) { FactoryBot.create(:theater, name: 'Export House', theater_class: Theater::DEFAULT) }
  let(:visiting) { FactoryBot.create(:theater, name: 'Export Visitors', theater_class: Theater::VISITING) }
  let(:resident) { FactoryBot.create(:theater, name: 'Export Residents', theater_class: Theater::RESIDENT) }
  let(:donor) { FactoryBot.create(:address, email: 'export.donor@example.com') }

  def rows_for(user, theater)
    FactoryBot.create(:donation_order, theater: theater, status: Order::PROCESSED, address: donor)
    report = described_class.new(Date.current - 1.day, Date.current + 1.day, theater.id, user&.id,
                                 theater_ids: user ? user.theater_ids : [])
    allow(report).to receive(:save_report_to_filestore)
    report.create
    report.data.fetch('DON')
  end

  before { house }

  it 'has the donor and no email for a theater user who may not export email' do
    user = FactoryBot.create(:user, :producer, theaters: [visiting])

    rows = rows_for(user, visiting)

    expect(rows.pluck(:StagemgrPatronID)).to eq([donor.id])
    expect(rows.pluck(:Email)).to eq([''])
  end

  it 'has the email for a theater user of a resident company' do
    user = FactoryBot.create(:user, :producer, theaters: [resident])

    expect(rows_for(user, resident).pluck(:Email)).to eq(['export.donor@example.com'])
  end

  it 'has no email once the resident company is inactive' do
    user = FactoryBot.create(:user, :producer, theaters: [resident])
    resident.update!(status: Theater::INACTIVE)

    expect(rows_for(user, resident).pluck(:Email)).to eq([''])
  end

  it 'has the email for box office staff and administrators' do
    [FactoryBot.create(:user, :box_office), FactoryBot.create(:admin_user)].each do |user|
      expect(rows_for(user, visiting).pluck(:Email).uniq).to eq(['export.donor@example.com'])
    end
  end

  it 'has no email when the report has no reporting user' do
    expect(rows_for(nil, visiting).pluck(:Email)).to eq([''])
  end

  describe 'ClientPatronID, the External ID a theater keeps for the donor' do
    before do
      { visiting => 'EXT-VISITING', resident => 'EXT-RESIDENT' }.each do |theater, value|
        AddressTag.create!(address: donor, theater: theater, tag_label: AddressTag::EXTERNAL_ID, tag_value: value)
      end
    end

    it 'is that of the theater exported, for a user of several theaters' do
      user = FactoryBot.create(:user, :producer, theaters: [resident, visiting])

      expect(rows_for(user, visiting).pluck(:ClientPatronID)).to eq(['EXT-VISITING'])
      expect(rows_for(user, resident).pluck(:ClientPatronID)).to eq(['EXT-RESIDENT'])
    end

    it 'is blank for staff, whatever theaters their accounts name, with the donor id still there' do
      [FactoryBot.create(:user, :box_office, theaters: [visiting]), FactoryBot.create(:admin_user)].each do |user|
        rows = rows_for(user, visiting)

        expect(rows.pluck(:ClientPatronID).uniq).to eq([''])
        expect(rows.pluck(:StagemgrPatronID).uniq).to eq([donor.id])
      end
    end

    it 'is blank when the report has no reporting user' do
      expect(rows_for(nil, visiting).pluck(:ClientPatronID)).to eq([''])
    end

    it 'is that of the theater exported whatever theaters the report was given' do
      user = FactoryBot.create(:user, :producer, theaters: [resident, visiting])
      FactoryBot.create(:donation_order, theater: visiting, status: Order::PROCESSED, address: donor)

      [{}, { theater_ids: [resident.id] }, { theater_ids: [house.id] }].each do |options|
        report = described_class.new(Date.current - 1.day, Date.current + 1.day, visiting.id, user.id, **options)
        allow(report).to receive(:save_report_to_filestore)
        report.create

        expect(report.data.fetch('DON').pluck(:ClientPatronID)).to eq(['EXT-VISITING']), options.inspect
      end
    end

    it 'is blank for a theater user who does not belong to the theater exported' do
      user = FactoryBot.create(:user, :producer, theaters: [resident])

      expect(rows_for(user, visiting).pluck(:ClientPatronID)).to eq([''])
    end

    it 'is blank when the reporting user is not on file' do
      user = FactoryBot.create(:user, :producer, theaters: [visiting])
      user.destroy

      expect(rows_for(user, visiting).pluck(:ClientPatronID)).to eq([''])
    end
  end
end
