require 'rails_helper'

RSpec.describe TrgImport do
  let(:user) { User.create!(email: 'importer@example.com', password: 'sekritsekrit') }

  def filestore_for(csv)
    file_store = FileStore.new(user: user, worker: FileStore::IMPORT, notes: 'TRG import')
    file_store.datafile.attach(io: StringIO.new(csv), filename: 'trg.csv', content_type: 'text/csv')
    file_store.save!
    file_store
  end

  it 'reads headers whatever their case or surrounding spaces' do
    csv = <<~CSV
      firstname, LASTNAME ,prefix,fullname,address,city,statecode,postalcode,zip4,emailaddress1,homephone
      Casey,Patron,Dr.,,1 Main St,Chicago,IL,60601,1234,casey@example.com,312-555-0100
    CSV
    file_store = filestore_for(csv)

    expect { described_class.perform(file_store.id, 0) }.to change(Address, :count).by(1)

    imported = Address.find_by(email: 'casey@example.com')
    expect(imported.full_name).to eq('Casey Patron')
    expect(imported.zipcode).to eq('60601-1234')
    expect(file_store.reload.notes).to eq('Imported 1 contacts, merged 0 as attendees.')
  end
end
