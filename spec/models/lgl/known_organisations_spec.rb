# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Lgl::KnownOrganisations do
  it 'remembers numeric ids, given as strings or integers, and ignores the rest' do
    expect(described_class.add(['900070', 900_071, ' 900072 ', 'abc', '', nil, '900070'])).to eq(3)

    expect(%w[900070 900071 900072].map { |id| described_class.include?(id) }).to all(be(true))
    expect(described_class.include?(900_071)).to be(true)
    expect(described_class.include?('900073')).to be(false)
    expect(described_class.include?('abc')).to be(false)
    expect(described_class.include?(nil)).to be(false)
  end

  it 'stores each id with a 30-day expiry' do
    described_class.add(%w[900070])

    expect(Resque.redis.ttl(described_class.key('900070'))).to be_within(5).of(30.days.to_i)
  end

  it 'logs and swallows a Redis error when adding' do
    allow(Resque.redis).to receive(:set).and_raise(Redis::CannotConnectError)
    allow(Rails.logger).to receive(:error)

    expect(described_class.add(%w[900070])).to eq(0)
    expect(Rails.logger).to have_received(:error).with(/known organisations add failed: Redis::CannotConnectError/)
  end

  it 'logs and swallows a Redis error when looking up, answering false' do
    allow(Resque.redis).to receive(:get).and_raise(Redis::CannotConnectError)
    allow(Rails.logger).to receive(:error)

    expect(described_class.include?('900070')).to be(false)
    expect(Rails.logger).to have_received(:error).with(/known organisations lookup failed/)
  end
end
