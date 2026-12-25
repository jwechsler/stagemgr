require 'rails_helper'

RSpec.describe ProductionAttendeeExport, type: :model do
  let(:theater) { FactoryBot.create(:theater, name: 'Attendee Export Company', theater_class: Theater::VISITING) }
  let(:first) { FactoryBot.create(:production, theater: theater) }
  let(:second) { FactoryBot.create(:production, theater: theater) }
  let(:user) { FactoryBot.create(:admin_user) }

  it 'forwards an array of production ids to the report' do
    report = instance_double(ProductionAttendeeReport)
    expect(ProductionAttendeeReport).to receive(:new)
      .with([first.id, second.id].sort, true, user.id).and_return(report)
    expect(described_class).to receive(:send_report).with(report)

    described_class.perform([first.id, second.id], true, user.id)
  end

  it 'forwards a legacy scalar production id as a list of one' do
    report = instance_double(ProductionAttendeeReport)
    expect(ProductionAttendeeReport).to receive(:new)
      .with([first.id], false, user.id).and_return(report)
    expect(described_class).to receive(:send_report).with(report)

    described_class.perform(first.id, false, user.id)
  end

  it 'builds no report for a reporting user who does not exist' do
    expect(ProductionAttendeeReport).not_to receive(:new)
    expect(described_class).not_to receive(:send_report)

    described_class.perform([first.id], true, 0)
  end
end
