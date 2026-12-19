require 'rails_helper'

RSpec.describe MailingCardImport do
  let(:user) { User.create!(email: 'importer@example.com', password: 'sekritsekrit') }
  let(:header) { 'FirstName,LastName,FullName,Address1,Address2,Address3,City,State,Zip,Email,HomePhone' }

  before do
    allow(Resque).to receive(:enqueue)
    allow(NotificationMailer).to receive(:file_generated).and_call_original
  end

  def filestore_for(csv, filename: 'cards.csv')
    file_store = FileStore.new(user: user, worker: FileStore::IMPORT, notes: 'Mailing card import')
    file_store.datafile.attach(io: StringIO.new(csv), filename: filename, content_type: 'text/csv')
    file_store.save!
    file_store
  end

  def run(*rows, head: header, production_id: 0, filename: 'cards.csv')
    file_store = filestore_for(([head] + rows).join("\n") + "\n", filename: filename)
    described_class.perform(file_store.id, production_id)
    file_store.reload
  end

  def report_count
    FileStore.where(worker: FileStore::REPORT).count
  end

  def result_file
    FileStore.where(worker: FileStore::REPORT).order(:id).last
  end

  def result_rows
    CSV.parse(result_file.datafile.download, headers: true)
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

  describe 'a file missing required headers' do
    it 'is refused, naming every missing column, and imports nothing' do
      head = 'FirstName,LastName,FullName,Address1,City,Zip,Email'

      notes = nil
      expect { notes = run('Casey,Patron,,1 Main St,Chicago,60601,casey@example.com', head: head).notes }
        .not_to change(Address, :count)

      expect(notes).to eq('Error: Missing required columns: Address2, Address3, State, HomePhone')
      expect(report_count).to eq(0)
      expect(NotificationMailer).not_to have_received(:file_generated)
      expect(Resque).not_to have_received(:enqueue)
    end

    it 'refuses an empty file the same way' do
      file_store = filestore_for('')

      expect { described_class.perform(file_store.id, 0) }.not_to change(Address, :count)

      expect(file_store.reload.notes).to eq("Error: Missing required columns: #{described_class::HEADERS.join(', ')}")
      expect(report_count).to eq(0)
      expect(NotificationMailer).not_to have_received(:file_generated)
      expect(Resque).not_to have_received(:enqueue)
    end
  end

  # An invalid email fails Address validation on save!, a realistic bad row.
  describe 'a file with one failing row among good ones' do
    let(:rows) do
      ['Casey,Patron,,1 Main St,,,Chicago,IL,60601,casey@example.com,',
       'Bad,Row,,2 Main St,,,Chicago,IL,60602,not-an-email,',
       'Dana,Guest,,3 Main St,,,Chicago,IL,60603,dana@example.com,']
    end

    it 'imports the good rows and keeps the notes summary' do
      notes = nil
      expect { notes = run(*rows).notes }.to change(Address, :count).by(2)

      expect(Address.where(email: %w[casey@example.com dana@example.com]).count).to eq(2)
      expect(Address.where(full_name: 'Bad Row')).to be_empty
      expect(notes).to eq('Imported 3 contacts, merged 0 as attendees.')
      expect(Resque).to have_received(:enqueue).with(AddAddressToMyEmmaJob, anything, 0).twice
    end

    it 'writes a result file mirroring the upload with the error on the bad row only' do
      run(*rows, filename: 'Cards (Dec).csv')

      expect(result_file.file_name).to eq('mailing_card_import_results_Cards_Dec.csv')
      expect(result_rows.headers).to eq(header.split(',') + ['Error'])
      expect(result_rows['FirstName']).to eq(%w[Casey Bad Dana])
      expect(result_rows['Email']).to eq(%w[casey@example.com not-an-email dana@example.com])
      errors = result_rows['Error']
      expect(errors.values_at(0, 2)).to eq([nil, nil])
      expect(errors[1]).to start_with('ActiveRecord::RecordInvalid:')
    end

    it 'emails the uploader the result file' do
      expect { run(*rows) }.to change { ActionMailer::Base.deliveries.size }.by(1)

      expect(NotificationMailer).to have_received(:file_generated).with(result_file)
    end
  end

  it 'writes a result file with every Error blank and sends no email for a clean file' do
    expect { run('Casey,Patron,,1 Main St,,,Chicago,IL,60601,casey@example.com,') }
      .to change { report_count }.by(1)

    expect(result_rows['Error']).to eq([nil])
    expect(NotificationMailer).not_to have_received(:file_generated)
  end

  it 'names the production in the notes, links the contact and enqueues its MyEmma list' do
    production = FactoryBot.create(:production)

    notes = run('Casey,Patron,,1 Main St,,,Chicago,IL,60601,casey@example.com,', production_id: production.id).notes

    imported = Address.find_by(email: 'casey@example.com')
    expect(notes).to eq("Imported 1 contacts, merged 0 as attendees #{production.name}.")
    expect(imported.productions).to eq([production])
    expect(Resque).to have_received(:enqueue).with(AddAddressToMyEmmaJob, imported.id, production.id)
  end

  it 'counts a row whose email matches an existing customer as merged, updating that customer' do
    existing = FactoryBot.create(:address, first_name: 'Casey', last_name: 'Patron', full_name: 'Casey Patron',
                                           email: 'casey@example.com', city: 'Evanston')

    notes = nil
    expect { notes = run('Casey,Patron,,1 Main St,,,Chicago,IL,60601,casey@example.com,').notes }
      .not_to change(Address, :count)

    expect(notes).to eq('Imported 1 contacts, merged 1 as attendees.')
    expect(existing.reload.city).to eq('Chicago')
    expect(Resque).to have_received(:enqueue).with(AddAddressToMyEmmaJob, existing.id, 0)
  end

  it 'enqueues the surviving customer after merging a new contact into an existing one' do
    existing = FactoryBot.create(:address, first_name: 'Casey', last_name: 'Patron', full_name: 'Casey Patron',
                                           email: nil, line1: '9 Elm St', city: 'Evanston')

    notes = nil
    expect { notes = run('Casey,Patron,,1 Main St,,,Chicago,IL,60601,casey@example.com,').notes }
      .not_to change(Address, :count)

    expect(notes).to eq('Imported 1 contacts, merged 1 as attendees.')
    expect(Address.find_by(email: 'casey@example.com')).to eq(existing)
    expect(Resque).to have_received(:enqueue).once
    expect(Resque).to have_received(:enqueue).with(AddAddressToMyEmmaJob, existing.id, 0)
  end

  it 'skips a row that yields no name without enqueuing anything' do
    notes = nil
    expect { notes = run(',,,1 Main St,,,Chicago,IL,60601,nameless@example.com,').notes }
      .not_to change(Address, :count)

    expect(notes).to eq('Imported 1 contacts, merged 0 as attendees.')
    expect(result_rows['Error']).to eq([nil])
    expect(Resque).not_to have_received(:enqueue)
  end

  # A blank Email used to be looked up as is and match some customer with no
  # email on file, overwriting that customer's name and address.
  it 'leaves a customer with no email alone for a row with a blank Email and creates a new contact' do
    no_email = FactoryBot.create(:address, first_name: 'Other', last_name: 'Person', full_name: 'Other Person',
                                           email: nil, line1: '9 Elm St', city: 'Evanston')
    before = no_email.reload.attributes.except('updated_at')

    expect { run('Casey,Patron,,,,,,,,,') }.to change(Address, :count).by(1)

    expect(no_email.reload.attributes.except('updated_at')).to eq(before)
    created = Address.order(:id).last
    expect(created.full_name).to eq('Casey Patron')
    expect(created.email).to be_blank
    expect(result_rows['Error']).to eq([nil])
  end
end
