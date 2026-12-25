require 'rails_helper'

RSpec.describe MailingList do
  describe '.client_patron_id_for' do
    let(:address) { instance_double(Address) }

    it 'returns the external_id stripped of whitespace when one is set' do
      allow(address).to receive(:external_id).with([99]).and_return('TRG-99812')
      expect(described_class.client_patron_id_for(address, [99])).to eq('TRG-99812')
    end

    it 'returns empty string when no external_id is registered' do
      allow(address).to receive(:external_id).with([99]).and_return('')
      expect(described_class.client_patron_id_for(address, [99])).to eq('')
    end

    it 'trims whitespace-only external_id to empty string' do
      allow(address).to receive(:external_id).with([99]).and_return('   ')
      expect(described_class.client_patron_id_for(address, [99])).to eq('')
    end
  end

  describe '.mailing_hash_from_buyer' do
    let(:address) do
      instance_double(Address,
                      id: 12_345,
                      first_name: 'A', last_name: 'B', full_name: 'A B',
                      email: 'a@example.com', line1: '1 St', line2: nil,
                      city: 'Chi', state: 'IL', zipcode: '60000', phone: '312')
    end

    before do
      allow(address).to receive(:external_id).with([]).and_return('')
      allow(address).to receive(:external_id).with([7]).and_return('EXT-77')
    end

    it 'blanks the email when allow_email_export is false' do
      hash = described_class.mailing_hash_from_buyer(address, false, [])
      expect(hash[:Email]).to eq('')
    end

    it 'includes the email when allow_email_export is true' do
      hash = described_class.mailing_hash_from_buyer(address, true, [])
      expect(hash[:Email]).to eq('a@example.com')
    end

    it 'always sets StagemgrPatronID to address.id' do
      hash = described_class.mailing_hash_from_buyer(address, true, [7])
      expect(hash[:StagemgrPatronID]).to eq(12_345)
    end

    it 'populates ClientPatronID from the per-theater external_id when one exists' do
      hash = described_class.mailing_hash_from_buyer(address, true, [7])
      expect(hash[:ClientPatronID]).to eq('EXT-77')
    end

    it 'leaves ClientPatronID blank when no external_id is registered' do
      hash = described_class.mailing_hash_from_buyer(address, true, [])
      expect(hash[:ClientPatronID]).to eq('')
    end
  end

  # The instance builder decides whose External ID a row may carry from the
  # reporting user: a theater user's own theaters, and nobody else's.
  describe '#mailing_hash_from_buyer' do
    let(:theater_a) { FactoryBot.create(:theater) }
    let(:theater_b) { FactoryBot.create(:theater) }
    let(:elsewhere) { FactoryBot.create(:theater) }
    let(:address) { FactoryBot.create(:address) }

    before do
      { theater_a => 'EXT-A', theater_b => 'EXT-B', elsewhere => 'EXT-ELSEWHERE' }.each do |theater, value|
        AddressTag.create!(address: address, theater: theater, tag_label: AddressTag::EXTERNAL_ID, tag_value: value)
      end
    end

    def client_patron_id(user, row_theater = nil, theater_ids: user&.theater_ids)
      report = described_class.new(user&.id, theater_ids: theater_ids)
      report.mailing_hash_from_buyer(address.reload, false, row_theater&.id).slice(:ClientPatronID, :StagemgrPatronID)
    end

    it "is the row's theater's External ID for a theater user who belongs to that theater" do
      user = FactoryBot.create(:user, :producer, theaters: [theater_a, theater_b])

      expect(client_patron_id(user, theater_a)).to eq(ClientPatronID: 'EXT-A', StagemgrPatronID: address.id)
      expect(client_patron_id(user, theater_b)).to eq(ClientPatronID: 'EXT-B', StagemgrPatronID: address.id)
    end

    it 'is blank on a row of a theater the user does not belong to' do
      user = FactoryBot.create(:user, :producer, theaters: [theater_a])

      expect(client_patron_id(user, elsewhere)[:ClientPatronID]).to eq('')
      expect(client_patron_id(user, elsewhere, theater_ids: [elsewhere.id])[:ClientPatronID]).to eq('')
    end

    it "is one of the user's theaters' External IDs on a row about no one theater" do
      user = FactoryBot.create(:user, :producer, theaters: [theater_b])

      expect(client_patron_id(user)[:ClientPatronID]).to eq('EXT-B')
      expect(client_patron_id(user, theater_ids: [theater_b.id, elsewhere.id])[:ClientPatronID]).to eq('EXT-B')
    end

    it 'is blank for box office staff and administrators, with the patron id still there' do
      [FactoryBot.create(:user, :box_office, theaters: [theater_a]),
       FactoryBot.create(:admin_user, theaters: [theater_a]),
       FactoryBot.create(:admin_user)].each do |user|
        [nil, theater_a].each do |row_theater|
          expect(client_patron_id(user, row_theater, theater_ids: [theater_a.id]))
            .to eq(ClientPatronID: '', StagemgrPatronID: address.id), user.permission_level
        end
      end
    end

    it 'is blank when the report has no reporting user' do
      expect(client_patron_id(nil, theater_a, theater_ids: [theater_a.id])[:ClientPatronID]).to eq('')
      expect(client_patron_id(nil, theater_ids: [theater_a.id])[:ClientPatronID]).to eq('')
    end
  end
end
