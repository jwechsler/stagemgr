require 'rails_helper'
require 'csv'

RSpec.describe NotificationMailer, type: :mailer do
  describe '#broadcast_log_generated' do
    let(:theater) { FactoryBot.create(:theater) }
    let(:production) { FactoryBot.create(:production, theater: theater) }
    let(:performance) do
      perf = FactoryBot.create(:performance, production: production)
      # Update performance_code to match the production's code prefix
      perf.update!(performance_code: "#{production.production_code}-TEST-123")
      perf
    end
    let(:user) { FactoryBot.create(:user) }
    let(:broadcast) do
      FactoryBot.create(:performance_broadcast,
                        performance: performance,
                        user: user,
                        subject: 'Important Update',
                        from_address: 'test@example.com',
                        body: 'Test body')
    end

    let(:file_store) do
      store = FileStore.new
      store.user = user
      store.worker = FileStore::REPORT
      store.notes = "Broadcast log: #{performance.performance_code} - \"#{broadcast.subject}\""

      # Create a temporary CSV file
      csv_content = CSV.generate do |csv|
        csv << ['Last Name', 'First Name', 'Phone', 'Email', 'Performance Code', 'Status']
        csv << ['Smith', 'John', '555-0001', 'john@example.com', 'TEST-123', 'Email Queued']
        csv << ['Doe', 'Jane', '555-0002', 'jane@example.com', 'TEST-123', '']
      end

      temp_file = Tempfile.new(['broadcast-log', '.csv'])
      temp_file.write(csv_content)
      temp_file.rewind

      store.datafile.attach(
        io: temp_file,
        filename: 'broadcast-log-test.csv',
        content_type: 'text/csv'
      )

      store.save!
      temp_file.close
      temp_file.unlink

      store
    end

    let(:recipient_email) { 'boxoffice@example.com' }

    it 'sends email to the recipient' do
      mail = NotificationMailer.broadcast_log_generated(file_store, recipient_email)

      expect(mail.to).to eq([recipient_email])
    end

    it 'uses correct from address' do
      mail = NotificationMailer.broadcast_log_generated(file_store, recipient_email)

      expect(mail.from).to eq([Rails.configuration.x.email_address['software_address']])
    end

    it 'has correct subject' do
      mail = NotificationMailer.broadcast_log_generated(file_store, recipient_email)

      expect(mail.subject).to eq('Broadcast Email Log Ready')
    end

    it 'includes file name in body' do
      mail = NotificationMailer.broadcast_log_generated(file_store, recipient_email)

      expect(mail.body.encoded).to include('broadcast-log-test.csv')
    end

    it 'includes notes in body' do
      mail = NotificationMailer.broadcast_log_generated(file_store, recipient_email)

      expect(mail.body.encoded).to include(performance.performance_code)
      expect(mail.body.encoded).to include('Important Update')
    end

    it 'attaches CSV file' do
      mail = NotificationMailer.broadcast_log_generated(file_store, recipient_email)

      expect(mail.attachments.size).to eq(1)
      expect(mail.attachments.first.filename).to eq('broadcast-log-test.csv')
      expect(mail.attachments.first.content_type).to include('text/csv')
    end

    it 'includes explanation text in body' do
      mail = NotificationMailer.broadcast_log_generated(file_store, recipient_email)

      expect(mail.body.encoded).to include('all orders for the performance')
      expect(mail.body.encoded).to include('which recipients were sent')
    end

    context 'when datafile is not attached' do
      let(:file_store_without_file) do
        store = FileStore.new
        store.user = user
        store.worker = FileStore::REPORT
        store.notes = 'Broadcast log without file'
        store.save!
        store
      end

      it 'does not send email when file is not attached' do
        mail = NotificationMailer.broadcast_log_generated(file_store_without_file, recipient_email)

        # The mailer wraps the nil result in a NullMail object
        expect(mail.message).to be_a(ActionMailer::Base::NullMail)
      end
    end
  end

  describe '#file_generated' do
    let(:user) { FactoryBot.create(:user) }

    def mail_for(notes)
      file = FileStore.new(user: user, worker: FileStore::REPORT, notes: notes)
      file.datafile.attach(io: StringIO.new("name\nPat\n"), filename: 'attendees.csv', content_type: 'text/csv')
      file.save!
      described_class.file_generated(file)
    end

    # The mail has an attachment, so its HTML is one part of several.
    def html_of(mail)
      Capybara.string((mail.html_part || mail).decoded)
    end

    it 'sends the user the file, with a warning paragraph apart from the notes when it carries the notice' do
      mail = mail_for("Attendees\n#{FileStore::OPT_INS_UNREADABLE_NOTICE}")
      html = html_of(mail)

      expect(mail.to).to eq([user.email])
      expect(mail.attachments.map(&:filename)).to eq(['attendees.csv'])
      expect(html).to have_css('p', text: "Warning: #{FileStore::OPT_INS_UNREADABLE_NOTICE}", normalize_ws: true)
      expect(html.find('i').text.strip).to eq('Attendees')
    end

    it 'shows the notes and no warning when the file carries no notice' do
      html = html_of(mail_for('Attendees'))

      expect(html.find('i').text.strip).to eq('Attendees')
      expect(html).to have_no_text('Warning:')
    end

    it 'shows neither notes nor warning when the file has no notes' do
      html = html_of(mail_for(nil))

      expect(html).to have_text('attendees.csv')
      expect(html).to have_no_css('i')
      expect(html).to have_no_text('Warning:')
    end
  end

  describe '#donor_levels_imported' do
    let(:user) { FactoryBot.create(:user) }
    let(:upload) do
      store = FileStore.new(user: user, worker: FileStore::IMPORT, format: FileStore::DONATION_LEVELS_IMPORT_FORMAT)
      store.datafile.attach(io: StringIO.new("x\n"), filename: 'donors.csv', content_type: 'text/csv')
      store.tap(&:save!)
    end
    let(:counts) do
      { rows: 9, updated: 3, cleared: 1, unchanged: 2, unmatched: 1, bad_id: 1, blank_id: 1, in_review: 1,
        organisation: 4, sent_to_matching: 2 }
    end

    it 'sends the uploader the counts, saying no rows had errors when there is no result file' do
      mail = described_class.donor_levels_imported(upload, counts)
      body = mail.body.encoded

      expect(mail.to).to eq([user.email])
      expect(mail.subject).to eq('Donor levels import complete')
      expect(body).to include('donors.csv', 'Constituents in file: 9', 'Customer records updated: 4',
                              'Update errors: 3', 'Unchanged: 2', 'not in the file: 0', 'No rows had errors',
                              'Unlinked LGL constituents sent to LGL matching: 2',
                              'Organisations (not synced): 4')
      expect(mail.attachments).to be_empty
    end

    it 'attaches the result file listing the rows with errors' do
      result = FileStore.new(user: user, worker: FileStore::REPORT)
      result.datafile.attach(io: StringIO.new("Error\nbad\n"), filename: 'donor_import_results_donors.csv',
                             content_type: 'text/csv')
      result.save!

      mail = described_class.donor_levels_imported(upload, counts, result)

      expect(mail.attachments.map(&:filename)).to eq(['donor_import_results_donors.csv'])
      expect(mail.body.encoded).to include('lists the rows with errors')
    end

    it "counts the spouses given their partner's level, updated or unchanged, and the absent customers cleared" do
      run_counts = counts.merge(spouse_updated: 2, spouse_unchanged: 3, cleared_absent: 6)
      body = described_class.donor_levels_imported(upload, run_counts).body.encoded

      expect(body).to include("Spouses given their partner's donor level: 2", 'Spouses unchanged: 3',
                              'Customers cleared because they were not in the file: 6')
      expect(body).not_to include('Spouse levels not checked')
    end

    it 'says spouse levels were not checked, and lists no cleared customers, when the spouse pass failed' do
      body = described_class.donor_levels_imported(upload, counts.merge(spouses_not_checked: 1)).body.encoded

      expect(body).to include('Spouse levels not checked: LGL error; absent customers were not cleared')
      expect(body).not_to include('Customers cleared because they were not in the file')
    end
  end

  describe '#inactivity_warning' do
    it 'tells the user the date and links to the sign-in page' do
      FactoryBot.create(:theater, name: 'Test House', theater_class: Theater::DEFAULT)
      user = FactoryBot.create(:user, email: 'idle@example.com')

      mail = described_class.inactivity_warning(user, Date.new(2027, 1, 22))

      expect(mail.to).to eq(['idle@example.com'])
      expect(mail.subject).to eq('Your Test House ticketing account will be deactivated on January 22, 2027')
      expect(mail.body.encoded).to include('Test House', 'idle@example.com', 'January 22, 2027', '/login')
    end
  end

  describe '#membership_expiry_failed_alert' do
    let(:failures) do
      [{ id: 41, member_code: 'TW-AAAAAA', expires_on: Date.new(2026, 10, 5), error: 'ActiveRecord::RecordInvalid: Address is invalid' },
       { id: 42, member_code: nil, expires_on: Date.new(2026, 10, 4), error: 'RuntimeError: boom' }]
    end
    let(:mail) { described_class.membership_expiry_failed_alert(failures, 'boxoffice@example.com') }

    it 'lists each membership with a link, its expiry date and the error' do
      body = mail.body.encoded

      expect(mail.to).to eq(['boxoffice@example.com'])
      expect(mail.subject).to eq('2 memberships could not be expired')
      expect(body).to include('TW-AAAAAA', '/admin/memberships/41', 'October 05, 2026', 'Address is invalid')
      expect(body).to include('Membership 42', '/admin/memberships/42', 'RuntimeError: boom')
    end
  end

  describe '#additional_donation_failed_alert' do
    let(:order) { FactoryBot.create(:ticket_order) }
    let(:failures) do
      [{ amount: 25.to_d, theater: 'Box Office Theater', reason: 'card_declined' },
       { amount: 10.to_d, theater: 'Visiting Theater', reason: ChargeAfterChecks::UNEXPECTED_DONATION_ERROR_REASON }]
    end
    let(:mail) { described_class.additional_donation_failed_alert(order, 'boxoffice@example.com', failures) }

    it 'lists each failed donation passed in, with its amount, theater and reason' do
      body = mail.body.encoded

      expect(mail.to).to eq(['boxoffice@example.com'])
      expect(mail.subject).to include("Order #{order.id}")
      expect(body).to include('$25.00 to Box Office Theater (card_declined)')
      expect(body).to include('$10.00 to Visiting Theater (system error, the developers have been notified)')
    end
  end

  describe '#refunded_fulfilled_item_alert' do
    let(:order) { FactoryBot.create(:ticket_order) }
    let(:recipient) { 'boxoffice@example.com' }

    def audit_refund(user)
      Audited::Audit.create!(auditable: order, action: 'update', user: user,
                             audited_changes: { 'status' => [Order::FULFILLED, Order::REFUNDED] })
    end

    it 'addresses the alert to the recipient from the box office' do
      mail = NotificationMailer.refunded_fulfilled_item_alert(order, recipient)

      expect(mail.to).to eq([recipient])
      expect(mail.from).to eq([Rails.configuration.x.email_address['box_office']])
      expect(mail.subject).to eq("Warning: Fulfilled order #{order.id} refunded")
    end

    it 'names the user whose audit recorded the refund' do
      audit_refund(FactoryBot.create(:user, email: 'refunder@example.com'))

      mail = NotificationMailer.refunded_fulfilled_item_alert(order, recipient)

      expect(mail.body.to_s).to include("Order ##{order.id}, which had already been fulfilled, " \
                                        'has been refunded by refunder@example.com')
    end

    it 'says the refunder is unrecorded when the refund audit has no user' do
      audit_refund(nil)

      mail = NotificationMailer.refunded_fulfilled_item_alert(order, recipient)

      expect(mail.body.to_s).to include('has been refunded by an unrecorded user')
    end
  end
end
