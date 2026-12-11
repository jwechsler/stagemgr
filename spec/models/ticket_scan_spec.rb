require 'rails_helper'

# One scan attempt by an usher's phone, kept as the door's audit trail.
RSpec.describe TicketScan do
  let(:device) { FactoryBot.create(:scanner_device) }

  def scan_with(**attrs)
    described_class.new({ scanner_device: device, result: TicketScan::ADMITTED, scanned_at: Time.current }.merge(attrs))
  end

  it 'accepts each known result' do
    TicketScan::RESULTS.each do |result|
      expect(scan_with(result: result)).to be_valid, result
    end
  end

  it 'rejects an unknown or missing result' do
    expect(scan_with(result: 'maybe')).not_to be_valid
    expect(scan_with(result: nil)).not_to be_valid
  end

  it 'needs a scan time and a device' do
    expect(scan_with(scanned_at: nil)).not_to be_valid
    expect(scan_with(scanner_device: nil)).not_to be_valid
  end

  it 'does not need an order' do
    ticket_scan = FactoryBot.create(:ticket_scan, scanner_device: device, order: nil, result: TicketScan::NOT_VALID)

    expect(ticket_scan).to be_persisted
    expect(device.ticket_scans).to eq([ticket_scan])
  end

  it 'scopes admitted scans' do
    admitted = FactoryBot.create(:ticket_scan, result: TicketScan::ADMITTED)
    FactoryBot.create(:ticket_scan, result: TicketScan::NOT_VALID)

    expect(described_class.admitted).to eq([admitted])
    expect(admitted).to be_admitted
  end
end
