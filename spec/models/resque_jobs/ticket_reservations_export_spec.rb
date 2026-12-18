require 'rails_helper'

RSpec.describe TicketReservationsExport, type: :model do
  let(:reporting_user_id) { 42 }

  it 'runs on the report queue' do
    expect(described_class.instance_variable_get(:@queue)).to eq(:report)
  end

  it 'builds the report for the order ids and the user and notifies the user' do
    report = instance_double(TicketReservationsReport)
    expect(TicketReservationsReport).to receive(:new).with([3, 1, 2], reporting_user_id).and_return(report)
    expect(described_class).to receive(:send_report).with(report)

    described_class.perform([3, 1, 2], reporting_user_id)
  end

  it 'notifies the user with the file store the report creates' do
    file_store = instance_double(FileStore)
    report = instance_double(TicketReservationsReport, create: file_store)
    allow(TicketReservationsReport).to receive(:new).and_return(report)
    expect(described_class).to receive(:notify_user_on_completion).with(file_store)

    described_class.perform([5], reporting_user_id)
  end
end
