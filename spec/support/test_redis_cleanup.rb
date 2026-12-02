# frozen_string_literal: true

# Clears the Resque jobs a Cucumber scenario left behind, and nothing else.
#
# Resque.redis is a Redis::Namespace ("stagemgr:test" in the test
# environment). Its #keys returns this namespace's keys with the prefix
# stripped, and #del puts the prefix back, so the deletion cannot reach a key
# outside the namespace, such as development's stagemgr:development:* queues.
#
# In the test environment Redis itself is in-process: the Gemfile's
# `require: 'fakeredis/rspec'` loads fakeredis during Bundler.require, before
# config/initializers/resque.rb builds its client, so RSpec and Cucumber both
# talk to Redis::Connection::Memory and each run has its own private store.
# This helper keeps the cleanup safe should that ever change.
#
# Loaded by features/support/env.rb; specced in
# spec/config/test_redis_cleanup_spec.rb.
module TestRedisCleanup
  BATCH_SIZE = 500

  module_function

  def clear!(redis = Resque.redis)
    redis.keys('*').each_slice(BATCH_SIZE) { |keys| redis.del(*keys) }
  end
end
