require 'rails_helper'

RSpec.describe MailingCardImport do
  let(:user) { User.create!(email: 'importer@example.com', password: 'sekritsekrit') }

  before { allow(Resque).to receive(:enqueue) }

  def filestore_for(csv)
    file_store = FileStore.new(user: user, worker: FileStore::IMPORT, notes: 'Mailing card import')
    file_store.datafile.attach(io: StringIO.new(csv), filename: 'cards.csv', content_type: 'text/csv')
    file_store.save!
    file_store
  end

  it 'reads headers whatever their case or surrounding spaces' do
    csv = <<~CSV
      firstname, LASTNAME ,fullname,address1,address2,address3,city,state,zip,email,homephone
      Casey,Patron,,1 Main St,,,Chicago,IL,60601,casey@example.com,312-555-0100
    CSV
    file_store = filestore_for(csv)

    expect { described_class.perform(file_store.id, 0) }.to change(Address, :count).by(1)

    imported = Address.find_by(email: 'casey@example.com')
    expect(imported.full_name).to eq('Casey Patron')
    expect(imported.city).to eq('Chicago')
    expect(Resque).to have_received(:enqueue).with(AddAddressToMyEmmaJob, imported.id, 0)
    expect(file_store.reload.notes).to eq('Imported 1 contacts, merged 0 as attendees.')
  end
end
