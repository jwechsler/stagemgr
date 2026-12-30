require 'rails_helper'

RSpec.describe CartToken do
  let(:uuid) { SecureRandom.uuid }
  let(:token) { described_class.issue(uuid) }

  describe '.issue' do
    it 'signs the uuid' do
      expect(token).to be_a(String).and be_present
    end

    it 'is nil for a blank uuid' do
      expect([described_class.issue(nil), described_class.issue('')]).to eq([nil, nil])
    end
  end

  describe '.status' do
    it 'is valid for the uuid it was issued for' do
      expect(described_class.status(token, uuid)).to eq(:valid)
    end

    it 'is missing without a token' do
      expect(described_class.status(nil, uuid)).to eq(:missing)
      expect(described_class.status('', uuid)).to eq(:missing)
    end

    it 'is invalid for another uuid' do
      expect(described_class.status(token, SecureRandom.uuid)).to eq(:invalid)
    end

    it 'is invalid for an altered token' do
      expect(described_class.status("x#{token}", uuid)).to eq(:invalid)
      expect(described_class.status('not a token', uuid)).to eq(:invalid)
    end

    it 'is valid just inside 24 hours and invalid after' do
      token
      travel_to(23.hours.from_now + 59.minutes) { expect(described_class.status(token, uuid)).to eq(:valid) }
      travel_to(24.hours.from_now + 1.minute) { expect(described_class.status(token, uuid)).to eq(:invalid) }
    end

    it 'is invalid for a token signed for another purpose' do
      other = Rails.application.message_verifier(:cart_token).generate(uuid, purpose: :other)

      expect(described_class.status(other, uuid)).to eq(:invalid)
    end

    it 'is invalid without a uuid' do
      expect(described_class.status(token, nil)).to eq(:invalid)
      expect(described_class.status(token, '')).to eq(:invalid)
    end

    it 'does not raise for values that are not plain text' do
      parameters = ActionController::Parameters.new(a: '1')

      expect(described_class.status(parameters, uuid)).to eq(:invalid)
      expect(described_class.status(['a'], uuid)).to eq(:invalid)
      expect(described_class.status(token, parameters)).to eq(:invalid)
      expect(described_class.status("\xFF--\xFF", uuid)).to eq(:invalid)
    end
  end
end
