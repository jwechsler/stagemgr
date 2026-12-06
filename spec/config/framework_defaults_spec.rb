require 'rails_helper'

# Guards config.load_defaults 6.1 and the explicit holds in config/application.rb.
# authlogic 6.4.3 loaded ActiveRecord::Base during Bundler.require, so the
# Active Record and Active Job framework defaults were silently ignored. 6.5.0
# loads lazily. Of the Active Record 6.1 defaults, legacy_connection_handling
# was removed in Rails 7.1 and has_many_inversing is held off (checked below),
# so collection_cache_versioning (load_defaults 6.0; false out of the box) is
# the observable proof that load_defaults reaches ActiveRecord::Base.
# Active Job's skip_after_callbacks_if_terminated is not checked: Rails 7.0
# deprecates reading it and 7.1 makes the behaviour unconditional.
# urlsafe_csrf_tokens is not checked: Rails 7.1 removed the setting and CSRF
# tokens are always URL-safe.
RSpec.describe 'framework defaults' do
  it 'applies the Active Record load_defaults settings now that authlogic loads lazily' do
    expect(ActiveRecord::Base.collection_cache_versioning).to be(true)
  end

  it 'applies the Active Job 6.1 retry jitter' do
    expect(ActiveJob::Base.retry_jitter).to eq(0.15)
  end

  it 'tracks Active Storage variants' do
    expect(ActiveStorage.track_variants).to be(true)
  end

  it 'holds has_many_inversing off unless HAS_MANY_INVERSING=1' do
    expect(ActiveRecord::Base.has_many_inversing).to eq(ENV['HAS_MANY_INVERSING'] == '1')
  end

  it 'sets cookie SameSite protection to lax' do
    expect(Rails.application.config.action_dispatch.cookies_same_site_protection).to eq(:lax)
  end
end
