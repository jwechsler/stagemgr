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

  # Set in config/application.rb, not new_framework_defaults_7_0.rb:
  # rails-jquery-autocomplete loads ActionController::Base during
  # Bundler.require, so the same line in an initializer silently did nothing.
  it 'raises on open redirects from ActionController::Base' do
    expect(ActionController::Base.raise_on_open_redirects).to be(true)
  end

  it 'makes button_to render a button element' do
    expect(ActionView::Helpers::UrlHelper.button_to_generates_button_tag).to be(true)
  end

  it 'leaves the media attribute off stylesheet links that do not name one' do
    expect(ActionView::Helpers::AssetTagHelper.apply_stylesheet_media_default).to be(false)
  end

  # The 2027-01a flip. partial_inserts is a class attribute copied when
  # ActiveRecord::Base loads, the next three are read while a model class is
  # being defined, and the digest class is copied after initialization. All
  # five take effect from the defaults files because nothing loads
  # ActiveRecord::Base before config/initializers have run.
  describe 'the 7.0 and 7.1 settings switched on for 2027-01a' do
    it 'lists every column in an INSERT' do
      expect(ActiveRecord::Base.partial_inserts).to be(false)
      expect(Order.partial_inserts).to be(false)
    end

    it 'hashes cache keys and ETags with SHA256' do
      expect(ActiveSupport::Digest.hash_digest_class).to eq(OpenSSL::Digest::SHA256)
    end

    it 'raises on assignment to a readonly attribute' do
      expect(ActiveRecord.raise_on_assign_to_attr_readonly).to be(true)
    end

    it 'defines a readonly attribute so that changing it on a saved record raises' do
      model = Class.new(ApplicationRecord) do
        self.table_name = 'venues'
        attr_readonly :name
      end
      saved = model.instantiate('id' => 1, 'name' => 'Main Stage')

      expect { saved.name = 'Another name' }.to raise_error(ActiveRecord::ReadonlyAttributeError)
    end

    it 'validates a required parent only when its foreign key is new or changed' do
      expect(ActiveRecord.belongs_to_required_validates_foreign_key).to be(false)

      model = Class.new(ApplicationRecord) do
        self.table_name = 'venues'
        belongs_to :location
        def self.name = 'Venue'
      end
      missing = Location.maximum(:id).to_i + 1
      saved = model.instantiate('id' => 1, 'location_id' => missing)

      expect(saved).to be_valid
      saved.location_id = missing + 1
      expect(saved).not_to be_valid
      expect(saved.errors[:location]).to be_present
      expect(model.new).not_to be_valid
    end

    it 'generates a secure token when the record is initialized' do
      expect(ActiveRecord.generate_secure_token_on).to eq(:initialize)
    end

    # Both are set in config/application.rb: Rails reads them before
    # config/initializers run.
    it 'keeps the autoload roots off the load path' do
      expect(Rails.application.config.add_autoload_paths_to_load_path).to be(false)
      expect($LOAD_PATH.map(&:to_s)).not_to include(Rails.root.join('app/models').to_s, Rails.root.join('app/lib').to_s)
      expect($LOAD_PATH.map(&:to_s)).to include(Rails.root.join('lib').to_s)
    end

    # The second half reads the log device itself: a value that reaches the
    # configuration after the logger was created would pass the first line
    # and leave the file uncapped.
    it 'caps the test log at 100 MB' do
      expect(Rails.application.config.log_file_size).to eq(100.megabytes)

      devices = Rails.logger.broadcasts.filter_map { |logger| logger.instance_variable_get(:@logdev) }
      test_log = devices.find { |device| device.filename.to_s == Rails.root.join('log/test.log').to_s }
      expect(test_log).to be_present
      expect(test_log.instance_variable_get(:@shift_size)).to eq(100.megabytes)
    end
  end

  # Not yet switched on; each has its own batch in docs/rails-upgrade-plan.md.
  describe 'the settings still held at their earlier values' do
    it 'does not infer inverses for scoped associations' do
      expect(ActiveRecord::Base.automatic_scope_inversing).to be(false)
    end

    it 'derives keys with SHA1 and serializes signed messages with Marshal' do
      expect(ActiveSupport::KeyGenerator.hash_digest_class).to eq(OpenSSL::Digest::SHA1)
      expect(ActiveSupport::Messages::Codec.default_serializer).to eq(:marshal)
      expect(ActiveSupport::Messages::Metadata.use_message_serializer_for_metadata).to be_falsey
    end

    it 'keeps the transaction and commit callback behaviour' do
      expect(ActiveRecord::Base.run_commit_callbacks_on_first_saved_instances_in_transaction).to be(true)
      expect(ActiveRecord.before_committed_on_all_records).to be(false)
      expect(ActiveRecord.run_after_transaction_callbacks_in_order_defined).to be(false)
      expect(ActiveJob::Base.enqueue_after_transaction_commit).to eq(:never)
    end

    it 'keeps the serialization formats' do
      expect(ActiveRecord::Base.default_column_serializer).to eq(ActiveRecord::Coders::YAMLColumn)
      expect(ActiveRecord::Marshalling.format_version).to eq(6.1)
      expect(ActiveSupport::Cache.format_version).to eq(7.0)
    end

    # Reading either of these through its accessor raises a deprecation on
    # Rails 7.2, so the configuration is checked for the key instead.
    it 'leaves the settings Rails 7.2 has deprecated unassigned' do
      expect(Rails.application.config.active_record.to_h).not_to include(:commit_transaction_on_non_local_return)
      expect(Rails.application.config.active_job.to_h).not_to include(:use_big_decimal_serializer)
    end

    it 'does not switch YJIT on' do
      expect(Rails.application.config.yjit).to be(false)
    end
  end
end
