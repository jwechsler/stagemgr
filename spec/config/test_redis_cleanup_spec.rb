require 'rails_helper'
require Rails.root.join('spec/support/test_redis_cleanup')

# Cucumber clears Resque's keys before every scenario. These run against
# fakeredis (Gemfile: require 'fakeredis/rspec'), the same in-memory Redis
# Cucumber uses, and check that only the test namespace is touched.
RSpec.describe TestRedisCleanup do
  let(:raw) { Resque.redis.redis }

  it 'runs on the in-memory Redis in the test environment' do
    expect(raw._client.driver).to eq(Redis::Connection::Memory)
  end

  it 'deletes keys in the test namespace' do
    Resque.redis.set('probe', '1')
    Resque.redis.rpush('queue:default', 'job')

    described_class.clear!

    expect(raw.keys("#{Resque.redis.namespace}:*")).to be_empty
  end

  it 'leaves keys outside the test namespace alone' do
    raw.set('stagemgr:development:probe', '1')
    raw.set("#{Resque.redis.namespace}ing:probe", '1')
    raw.set('unrelated', '1')
    Resque.redis.set('probe', '1')

    described_class.clear!

    expect(raw.keys('*')).to contain_exactly(
      'stagemgr:development:probe', "#{Resque.redis.namespace}ing:probe", 'unrelated'
    )
  end

  it 'does nothing when the namespace is empty' do
    expect { described_class.clear! }.not_to raise_error
  end
end
