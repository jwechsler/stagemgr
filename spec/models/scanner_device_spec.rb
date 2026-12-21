require 'rails_helper'

# An usher's phone. Its pairing code and token are handed out once and kept
# only as SHA-256 digests.
RSpec.describe ScannerDevice do
  let(:device) { FactoryBot.create(:scanner_device) }

  def stored_values(record)
    record.reload.attributes.values.map(&:to_s)
  end

  it 'requires a name' do
    expect(described_class.new(name: '')).not_to be_valid
    expect(described_class.new(name: 'North Door')).to be_valid
  end

  describe '#issue_pairing_code!' do
    it 'returns a code, stores only its digest and expires it in 15 minutes' do
      freeze_time do
        code = device.issue_pairing_code!

        expect(code).to be_present
        expect(device.reload.pairing_code_digest).to eq(Digest::SHA256.hexdigest(code))
        expect(stored_values(device)).not_to include(code)
        expect(device.pairing_expires_at).to eq(15.minutes.from_now)
        expect(device).to be_awaiting_pairing
      end
    end

    it 'clears an existing token, so the old phone stops working' do
      _paired, token = described_class.pair!(device.issue_pairing_code!)
      expect(described_class.authenticate(token)).to eq(device)

      device.reload.issue_pairing_code!

      expect(device.reload.token_digest).to be_nil
      expect(described_class.authenticate(token)).to be_nil
    end
  end

  describe '.pair!' do
    it 'returns the device and a token once' do
      code = device.issue_pairing_code!

      paired, token = described_class.pair!(code)

      expect(paired).to eq(device)
      expect(token).to be_present
      expect(described_class.pair!(code)).to be_nil
    end

    it 'stores the token only as a digest and clears the pairing fields' do
      _paired, token = described_class.pair!(device.issue_pairing_code!)

      expect(device.reload.token_digest).to eq(Digest::SHA256.hexdigest(token))
      expect(stored_values(device)).not_to include(token)
      expect(device.pairing_code_digest).to be_nil
      expect(device.pairing_expires_at).to be_nil
      expect(device).to be_paired
      expect(device).not_to be_awaiting_pairing
    end

    it 'refuses an expired code' do
      code = device.issue_pairing_code!

      travel_to(16.minutes.from_now) do
        expect(described_class.pair!(code)).to be_nil
      end
    end

    it 'refuses a code for a revoked device' do
      code = device.issue_pairing_code!
      device.update!(revoked_at: Time.current)

      expect(described_class.pair!(code)).to be_nil
    end

    it 'refuses a blank or unknown code' do
      expect(described_class.pair!(nil)).to be_nil
      expect(described_class.pair!('')).to be_nil
      expect(described_class.pair!('no-such-code')).to be_nil
    end
  end

  describe '.authenticate' do
    let!(:token) { described_class.pair!(device.issue_pairing_code!).last }

    it 'finds the device by its token' do
      expect(described_class.authenticate(token)).to eq(device)
    end

    it 'finds nothing for an unknown or blank token' do
      expect(described_class.authenticate('unknown')).to be_nil
      expect(described_class.authenticate('')).to be_nil
      expect(described_class.authenticate(nil)).to be_nil
    end

    it 'finds nothing for a revoked device' do
      device.reload.revoke!

      expect(described_class.authenticate(token)).to be_nil
    end
  end

  describe '#revoke!' do
    it 'clears the token and pairing fields' do
      described_class.pair!(device.issue_pairing_code!)
      device.reload.issue_pairing_code!

      device.revoke!

      device.reload
      expect(device).to be_revoked
      expect(device.token_digest).to be_nil
      expect(device.pairing_code_digest).to be_nil
      expect(device.pairing_expires_at).to be_nil
      expect(device).not_to be_paired
      expect(device).not_to be_awaiting_pairing
    end
  end

  describe 'state predicates' do
    it 'is neither paired, awaiting pairing nor revoked when new' do
      expect(device).not_to be_paired
      expect(device).not_to be_awaiting_pairing
      expect(device).not_to be_revoked
    end

    it 'is no longer awaiting pairing once the code expires' do
      device.issue_pairing_code!

      travel_to(16.minutes.from_now) { expect(device).not_to be_awaiting_pairing }
    end
  end

  describe '#admits_venue?' do
    let(:studio_one) { FactoryBot.create(:venue, name: 'Studio One') }
    let(:studio_two) { FactoryBot.create(:venue, name: 'Studio Two') }

    it 'admits every venue, and no venue at all, when the device has no venue' do
      expect(device.venue).to be_nil

      expect(device.admits_venue?(studio_one)).to be(true)
      expect(device.admits_venue?(studio_two)).to be(true)
      expect(device.admits_venue?(nil)).to be(true)
    end

    it 'admits its own venue when the device has one' do
      device.update!(venue: studio_one)

      expect(device.admits_venue?(studio_one)).to be(true)
    end

    it 'refuses another venue, and no venue at all, when the device has one' do
      device.update!(venue: studio_one)

      expect(device.admits_venue?(studio_two)).to be(false)
      expect(device.admits_venue?(nil)).to be(false)
    end
  end

  describe '#seen!' do
    it 'writes last_seen_at when it is nil' do
      freeze_time do
        device.seen!

        expect(device.reload.last_seen_at).to eq(Time.current)
      end
    end

    it 'writes again when the last sighting is over a minute old' do
      freeze_time do
        device.update_column(:last_seen_at, 2.minutes.ago)

        device.seen!

        expect(device.reload.last_seen_at).to eq(Time.current)
      end
    end

    it 'does not write within a minute of the last sighting' do
      freeze_time do
        earlier = 30.seconds.ago
        device.update_column(:last_seen_at, earlier)

        expect { device.seen! }.not_to(change { device.reload.last_seen_at })
      end
    end
  end
end
