require 'rails_helper'

RSpec.describe NoticeLog do
  include ActiveSupport::Testing::TimeHelpers

  let(:directory) { Pathname.new(Dir.mktmpdir) }

  before { allow(described_class).to receive(:directory).and_return(directory) }
  after { FileUtils.remove_entry(directory) }

  it 'adds one JSON line per notice to the file of the day' do
    travel_to(Time.zone.local(2027, 1, 4, 23, 30)) do
      described_class.write('rate-limits', rule: 'scanner/ip', ip: '203.0.113.7')
      described_class.write('rate-limits', rule: "a\nb", ip: '203.0.113.8')
    end

    lines = directory.join('rate-limits-2027-01-04.log').readlines
    expect(lines.size).to eq(2)
    expect(JSON.parse(lines.first)).to eq('at' => '2027-01-04T23:30:00-06:00', 'rule' => 'scanner/ip',
                                          'ip' => '203.0.113.7')
  end

  it 'stops adding to a file that is full' do
    stub_const('NoticeLog::MAX_BYTES', 10)
    2.times { described_class.write('rate-limits', rule: 'scanner/ip') }

    expect(described_class.path_for('rate-limits', Date.current).readlines.size).to eq(1)
  end

  it 'logs a warning and carries on when it cannot write' do
    allow(File).to receive(:open).and_raise(Errno::ENOSPC)
    allow(Rails.logger).to receive(:warn)

    expect { described_class.write('rate-limits', rule: 'x') }.not_to raise_error
    expect(Rails.logger).to have_received(:warn).with(/\[notice-log\] could not write rate-limits/)
  end
end
