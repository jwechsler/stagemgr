require 'rails_helper'

RSpec.describe EmailListAttendees do
  let(:member) { instance_double(MyEmma::Member, email: 'Pat@Example.com') }
  let(:live_group) do
    { 'member_group_id' => 22, 'group_name' => 'Attendees',
      'active_count' => 3, 'optout_count' => 2, 'error_count' => 1 }
  end

  before do
    allow(MyEmma).to receive(:disabled?).and_return(false)
    allow(MyEmma::Group).to receive(:set_http_values)
    allow(MyEmma::Member).to receive(:set_http_values)
    allow(MyEmma::Member).to receive(:get_all_in_slices).with('/groups/22/members', 6).and_return([member])
    allow(Rails.logger).to receive(:warn)
    allow(Rails.logger).to receive(:error)
    stub_group('11', 404)
    stub_group('22', 200, live_group)
  end

  # Emma's answer as HTTParty gives it: a hash that also has a status code.
  def emma_response(code, body)
    body.dup.tap { |response| response.define_singleton_method(:code) { code } }
  end

  def stub_group(group_id, code, body = { 'error' => 'Emma says no' })
    allow(MyEmma::Group).to receive(:get).with("/groups/#{group_id}").and_return(emma_response(code, body))
  end

  # What the lookup gives for productions with these attendee groups.
  def lookup(*group_ids)
    described_class.for_productions(
      group_ids.map { |group_id| instance_double(Production, use_myemma_attendee_group: group_id) }
    )
  end

  def expect_unavailable(attendees, *group_ids)
    expect(attendees).to be_unavailable
    expect(attendees.unreadable_group_ids).to eq(group_ids)
  end

  def expect_available(attendees)
    expect(attendees).not_to be_unavailable
    expect(attendees.unreadable_group_ids).to eq([])
  end

  describe 'a group Emma has' do
    it 'gives its members by lower-case email' do
      attendees = lookup('22')

      expect(attendees.members_by_email).to eq('pat@example.com' => member)
      expect_available(attendees)
    end

    it 'leaves out a member with no email' do
      no_email = instance_double(MyEmma::Member, email: nil)
      allow(MyEmma::Member).to receive(:get_all_in_slices).and_return([no_email, member])

      expect(lookup('22').members_by_email).to eq('pat@example.com' => member)
    end

    it 'is asked for once when several productions share it' do
      lookup('22', '22')

      expect(MyEmma::Group).to have_received(:get).once
    end

    it 'is asked for after the Emma address and login are set' do
      lookup('22')

      expect(MyEmma::Group).to have_received(:set_http_values).ordered
      expect(MyEmma::Group).to have_received(:get).with('/groups/22').ordered
    end
  end

  describe 'a group Emma no longer has' do
    it 'has no members, is not flagged, and is named in a logged warning' do
      attendees = lookup('11')

      expect(attendees.members_by_email).to eq({})
      expect_available(attendees)
      expect(Rails.logger).to have_received(:warn).with(/attendee group 11 not found/)
    end

    it 'leaves the members of the other groups in place' do
      attendees = lookup('11', '22')

      expect(attendees.members_by_email).to eq('pat@example.com' => member)
      expect_available(attendees)
    end
  end

  describe 'a group that cannot be read' do
    [401, 403, 429, 500].each do |code|
      it "has no members, is flagged unavailable, and is logged as an error when Emma answers #{code}" do
        stub_group('33', code)

        attendees = lookup('33')

        expect(attendees.members_by_email).to eq({})
        expect_unavailable(attendees, '33')
        expect(Rails.logger).to have_received(:error).with(/could not read attendee group 33 \(HTTP #{code}\)/)
      end
    end

    [SocketError, Net::OpenTimeout, Errno::ECONNREFUSED].each do |error|
      it "is flagged unavailable, and logged as an error, after #{error}" do
        allow(MyEmma::Group).to receive(:get).with('/groups/33').and_raise(error)

        attendees = lookup('33')

        expect(attendees.members_by_email).to eq({})
        expect_unavailable(attendees, '33')
        expect(Rails.logger).to have_received(:error).with(/could not read attendee group 33 \(#{error}\)/)
      end
    end

    it 'is flagged unavailable when the member list raises, without logging the message' do
      allow(MyEmma::Member).to receive(:get_all_in_slices).and_raise(StandardError, 'pat@example.com')

      attendees = lookup('22')

      expect(attendees.members_by_email).to eq({})
      expect_unavailable(attendees, '22')
      expect(Rails.logger).to have_received(:error).with(/could not read attendee group 22 \(StandardError\)/)
      expect(Rails.logger).not_to have_received(:error).with(/pat@example\.com/)
    end

    it 'is flagged unavailable when Emma answers the member list with an error' do
      allow(MyEmma::Member).to receive(:get_all_in_slices).and_call_original
      allow(MyEmma::Member).to receive(:get).and_return(emma_response(500, { 'error' => 'Emma says no' }))

      expect_unavailable(lookup('22'), '22')
    end

    it 'is flagged while the members of the other groups are still given' do
      stub_group('33', 500)

      attendees = lookup('22', '11', '33')

      expect(attendees.members_by_email).to eq('pat@example.com' => member)
      expect_unavailable(attendees, '33')
    end
  end

  describe 'nothing to ask Emma for' do
    it 'has no members and is not flagged when MyEmma is disabled' do
      allow(MyEmma).to receive(:disabled?).and_return(true)

      attendees = lookup('22')

      expect(attendees.members_by_email).to eq({})
      expect_available(attendees)
      expect(MyEmma::Group).not_to have_received(:get)
    end

    it 'has no members and is not flagged when no production has a group' do
      attendees = lookup(nil, '')

      expect(attendees.members_by_email).to eq({})
      expect_available(attendees)
      expect(MyEmma::Group).not_to have_received(:get)
    end
  end

  describe 'Production#attendees_on_email_list' do
    it "gives the members of the production's own group" do
      production = Production.new(myemma_attendee_group: '22')

      expect(production.attendees_on_email_list).to eq('pat@example.com' => member)
    end

    it 'is empty, and does not raise, when the group cannot be read' do
      stub_group('33', 500)

      expect(Production.new(myemma_attendee_group: '33').attendees_on_email_list).to eq({})
    end
  end
end
