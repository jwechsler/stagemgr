require 'rails_helper'

RSpec.describe DeactivateIdleUsers, type: :job do
  include ActiveSupport::Testing::TimeHelpers

  let(:deliveries) { ActionMailer::Base.deliveries }

  before do
    FactoryBot.create(:theater, theater_class: Theater::DEFAULT)
    travel_to Time.zone.local(2026, 12, 22, 6, 30)
    deliveries.clear
  end

  # update_columns, so the timestamps do not trip the callback under test.
  def user_seen(time, **columns)
    FactoryBot.create(:user).tap do |user|
      user.update_columns(created_at: 5.years.ago, current_login_at: time, last_request_at: time, **columns)
    end
  end

  it 'warns a user idle for 11 months, once, and leaves the account Active' do
    user = user_seen(11.months.ago - 1.hour)

    expect(described_class.perform).to eq(warned: 1, deactivated: 0, failed: 0)
    travel 1.day
    expect(described_class.perform).to eq(warned: 0, deactivated: 0, failed: 0)

    expect(deliveries.map(&:to)).to eq([[user.email]])
    expect(user.reload).to have_attributes(status: User::ACTIVE, deactivates_on: Date.new(2027, 1, 22))
  end

  it 'leaves users seen within 11 months alone, whichever column shows it' do
    user_seen(10.months.ago)
    user_seen(2.years.ago, last_request_at: 1.day.ago)
    user_seen(nil, created_at: 1.month.ago)

    expect(described_class.perform).to eq(warned: 0, deactivated: 0, failed: 0)
  end

  it 'counts a never-used account from its creation' do
    user_seen(nil)

    expect(described_class.perform).to include(warned: 1)
  end

  it 'deactivates on the promised date and not before' do
    user = user_seen(3.years.ago)
    described_class.perform

    travel_to Time.zone.local(2027, 1, 21, 6, 30)
    expect(described_class.perform).to include(deactivated: 0)
    travel_to Time.zone.local(2027, 1, 22, 6, 30)
    expect(described_class.perform).to eq(warned: 0, deactivated: 1, failed: 0)

    expect(user.reload).to have_attributes(status: User::INACTIVE, deactivates_on: nil)
    expect(deliveries.size).to eq(1)
  end

  it 'treats a blank status as Active' do
    user = user_seen(3.years.ago, status: nil, deactivates_on: Date.current)

    described_class.perform

    expect(user.reload.status).to eq(User::INACTIVE)
  end

  it 'ignores accounts that are already Inactive' do
    user_seen(3.years.ago, status: User::INACTIVE)

    expect(described_class.perform).to eq(warned: 0, deactivated: 0, failed: 0)
  end

  it 'never warns or deactivates an administrator' do
    unwarned = user_seen(3.years.ago, is_administrator: true)
    promoted = user_seen(3.years.ago, is_administrator: true, deactivates_on: Date.current)

    expect(described_class.perform).to eq(warned: 0, deactivated: 0, failed: 0)
    expect([unwarned, promoted].map { |user| user.reload.status }).to all(eq(User::ACTIVE))
  end

  it 'drops an earlier warning when the administrator flag changes' do
    user = user_seen(3.years.ago, is_administrator: true, deactivates_on: Date.current)
    user.update!(is_administrator: false)

    expect(described_class.perform).to eq(warned: 1, deactivated: 0, failed: 0)
  end

  it 'gives a reactivated account a new warning and another month' do
    user = user_seen(3.years.ago, status: User::INACTIVE)
    user.update!(status: User::ACTIVE)

    expect(described_class.perform).to eq(warned: 1, deactivated: 0, failed: 0)
    expect(user.reload.status).to eq(User::ACTIVE)
  end

  it 'retries a warning that could not be sent, and still warns the others' do
    unlucky = user_seen(3.years.ago)
    lucky = user_seen(3.years.ago)
    allow(NotificationMailer).to receive(:inactivity_warning).and_call_original
    allow(NotificationMailer).to receive(:inactivity_warning).with(unlucky, anything).and_raise(Net::OpenTimeout)

    expect(described_class.perform).to eq(warned: 1, deactivated: 0, failed: 1)
    expect(unlucky.reload.deactivates_on).to be_nil
    expect(lucky.reload.deactivates_on).to be_present
  end

  # Postmark also calls a request invalid for its From address, which says
  # nothing about the user's.
  [Postmark::TimeoutError.new('timed out'), Postmark::InternalServerError.new(500), StandardError.new('boom'),
   Postmark::InvalidEmailRequestError.new(300, '{}', { 'Message' => "Invalid 'From' address" })]
    .each do |error|
    it "saves no date after #{error.class}, and warns the user on the next run" do
      user = user_seen(3.years.ago)
      allow(NotificationMailer).to receive(:inactivity_warning).and_raise(error)

      expect(described_class.perform).to eq(warned: 0, deactivated: 0, failed: 1)
      expect(user.reload.deactivates_on).to be_nil

      travel 1.day
      allow(NotificationMailer).to receive(:inactivity_warning).and_call_original
      expect(described_class.perform).to eq(warned: 1, deactivated: 0, failed: 0)
      expect(user.reload.deactivates_on).to eq(Date.new(2027, 1, 23))
      expect(deliveries.map(&:to)).to eq([[user.email]])
    end
  end

  # Such addresses predate the format check, so they are written past it.
  ['pat@', 'a@b', '@example.com', 'pat smith@example.com'].each do |malformed|
    it "sends no mail to the malformed address #{malformed.inspect}, and deactivates the account on its date" do
      user = user_seen(3.years.ago, email: malformed)
      allow(NotificationMailer).to receive(:inactivity_warning).and_call_original

      expect(described_class.perform).to eq(warned: 1, deactivated: 0, failed: 0)
      expect(user.reload).to have_attributes(status: User::ACTIVE, deactivates_on: Date.new(2027, 1, 22))

      travel_to Time.zone.local(2027, 1, 22, 6, 30)
      expect(described_class.perform).to eq(warned: 0, deactivated: 1, failed: 0)
      expect(user.reload.status).to eq(User::INACTIVE)
      expect(NotificationMailer).not_to have_received(:inactivity_warning)
      expect(deliveries).to be_empty
    end
  end

  it 'logs the user id, not the address, of an account with a malformed address' do
    user = user_seen(3.years.ago, email: 'pat@')
    allow(Rails.logger).to receive(:warn)

    described_class.perform

    expect(Rails.logger).to have_received(:warn).with(/user #{user.id} cannot be emailed: malformed address/)
    expect(Rails.logger).not_to have_received(:warn).with(/pat@/)
  end

  it 'still mails an address with spaces around it' do
    user_seen(3.years.ago, email: ' pat@example.com ')

    expect(described_class.perform).to eq(warned: 1, deactivated: 0, failed: 0)
    expect(deliveries.map(&:to)).to eq([['pat@example.com']])
  end

  it 'still sets a date when the address has bounced for good' do
    user = user_seen(3.years.ago)
    allow(NotificationMailer).to receive(:inactivity_warning)
      .and_raise(Postmark::InactiveRecipientError.new(406, '{}', { 'Message' => 'inactive' }))

    described_class.perform

    expect(user.reload.deactivates_on).to eq(Date.new(2027, 1, 22))
  end
end
