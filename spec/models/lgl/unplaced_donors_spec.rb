# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Lgl::UnplacedDonors do
  let(:found_at) { Time.zone.local(2026, 12, 1, 14, 30) }

  def entry(lgl_id, name, outcome = :no_contact)
    { lgl_id: lgl_id, name: name, outcome: outcome, recorded_at: found_at }
  end

  it 'round-trips the LGL id, name, outcome as a symbol and time through replace and all' do
    expect(described_class.replace([entry(930_001, 'Pat Silent', :not_created)])).to eq(1)

    stored = described_class.all
    expect(stored.size).to eq(1)
    expect(stored.first).to have_attributes(lgl_id: '930001', name: 'Pat Silent', outcome: :not_created,
                                            recorded_at: found_at)
  end

  it 'accepts Entry objects as well as hashes' do
    described_class.replace([described_class::Entry.new(lgl_id: '930002', name: 'Pat Entry', outcome: :no_name,
                                                        recorded_at: found_at)])

    expect(described_class.all.map(&:lgl_id)).to eq(%w[930002])
  end

  it 'overwrites the previous list on replace' do
    described_class.replace([entry('930001', 'Pat One')])
    described_class.replace([entry('930002', 'Pat Two')])

    expect(described_class.all.map(&:lgl_id)).to eq(%w[930002])
  end

  it 'leaves the list empty after replace with no entries' do
    described_class.replace([entry('930001', 'Pat One')])

    expect(described_class.replace([])).to eq(0)
    expect(described_class.all).to eq([])
  end

  it 'leaves the list empty after clear' do
    described_class.replace([entry('930001', 'Pat One')])

    described_class.clear

    expect(described_class.all).to eq([])
  end

  it 'reads an empty list when nothing was ever stored' do
    expect(described_class.all).to eq([])
  end

  it 'sorts by name case-insensitively, then by numeric LGL id' do
    described_class.replace([entry('100', 'pat zed'), entry('20', 'Pat Able'), entry('9', 'PAT ABLE'),
                             entry('5', 'Pat Mid')])

    expect(described_class.all.map(&:lgl_id)).to eq(%w[9 20 5 100])
  end

  it 'treats each listed outcome, as a symbol or string, as unplaced' do
    expect(described_class::OUTCOMES).to eq(%i[no_contact no_name invalid_email not_created])
    expect(described_class::OUTCOMES.map { |outcome| described_class.unplaced?(outcome) }).to all(be(true))
    expect(described_class.unplaced?('not_created')).to be(true)
  end

  it 'does not treat a linked, reviewed, organisation or missing outcome as unplaced' do
    expect([:linked, :review, :org_skipped, nil].map { |outcome| described_class.unplaced?(outcome) })
      .to all(be(false))
  end

  it 'labels an entry with the reason for its outcome' do
    described_class.replace([entry('930001', 'Pat Silent', :no_contact)])

    stored = described_class.all
    expect(stored.map(&:reason)).to eq(['No email or street address in LGL'])
  end

  it 'labels an entry with an unknown outcome by humanising it' do
    expect(described_class::Entry.new(lgl_id: '1', name: 'X', outcome: :something_else, recorded_at: nil).reason)
      .to eq('Something else')
  end

  it 'logs and swallows a Redis error when replacing, answering 0' do
    allow(Resque.redis).to receive(:set).and_raise(Redis::CannotConnectError)
    allow(Rails.logger).to receive(:error)

    expect(described_class.replace([entry('930001', 'Pat One')])).to eq(0)
    expect(Rails.logger).to have_received(:error).with(/unplaced donors replace failed: Redis::CannotConnectError/)
  end

  it 'logs and swallows a Redis error when clearing, answering nil' do
    allow(Resque.redis).to receive(:del).and_raise(Redis::CannotConnectError)
    allow(Rails.logger).to receive(:error)

    expect(described_class.clear).to be_nil
    expect(Rails.logger).to have_received(:error).with(/unplaced donors clear failed: Redis::CannotConnectError/)
  end

  it 'logs and swallows a Redis error when reading, answering an empty list' do
    allow(Resque.redis).to receive(:get).and_raise(Redis::CannotConnectError)
    allow(Rails.logger).to receive(:error)

    expect(described_class.all).to eq([])
    expect(Rails.logger).to have_received(:error).with(/unplaced donors read failed: Redis::CannotConnectError/)
  end
end
