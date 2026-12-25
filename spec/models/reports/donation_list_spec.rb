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
end
