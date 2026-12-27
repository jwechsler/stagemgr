require 'csv'

# A report that reads who opted in to email from MyEmma. The including block
# gives `report` (made for `reporting_user` without the right to export every
# email), `email_column`, `opted_in_column` (nil when the file has none) and
# `report_notes`, the notes the file has without a notice.
RSpec.shared_examples 'a report that goes on without MyEmma' do
  let(:reporting_user) { FactoryBot.create(:admin_user) }
  let(:production) { FactoryBot.create(:production, name: 'Outage Night') }
  let!(:order) do
    FactoryBot.create(:ticket_order, :for_a_single_ticket, :paid_with_credit_card,
                      performance: FactoryBot.create(:performance, production: production))
  end
  let(:file) { report.create }
  let(:rows) { CSV.parse(file.datafile.download, headers: true) }

  before do
    production.update_columns(myemma_attendee_group: '33')
    allow(MyEmma).to receive(:disabled?).and_return(false)
    allow(MyEmma::Group).to receive(:set_http_values)
  end

  def stub_group_status(code)
    allow(MyEmma::Group).to receive(:get).with('/groups/33').and_return(instance_double(HTTParty::Response, code: code))
  end

  def expect_file_without_opt_ins
    expect(file).to be_a(FileStore).and be_persisted
    expect(rows).not_to be_empty
    expect(rows.pluck(email_column).map(&:to_s).uniq).to eq([''])
    expect(rows.pluck(opted_in_column).uniq).to eq(['N']) if opted_in_column
  end

  it 'makes the file with nobody opted in, and a notice, when MyEmma answers with an error' do
    stub_group_status(500)

    expect_file_without_opt_ins
    expect(file.reload.notes).to eq("#{report_notes}\n#{FileStore::OPT_INS_UNREADABLE_NOTICE}")
  end

  it 'makes the file with nobody opted in, and a notice, when MyEmma cannot be reached' do
    allow(MyEmma::Group).to receive(:get).and_raise(SocketError)

    expect_file_without_opt_ins
    expect(file.reload.opt_ins_notice).to eq(FileStore::OPT_INS_UNREADABLE_NOTICE)
  end

  it 'carries no notice when the lookup worked' do
    members = { order.address.email.downcase => instance_double(MyEmma::Member) }
    allow(EmailListAttendees).to receive(:for_productions)
      .and_return(EmailListAttendees.new(members_by_email: members))

    expect(rows).not_to be_empty
    expect(rows.pluck(opted_in_column)).to include('Y') if opted_in_column
    expect(file.reload.notes).to eq(report_notes)
  end

  it 'carries no notice when Emma no longer has the group' do
    stub_group_status(404)

    expect_file_without_opt_ins
    expect(file.reload.notes).to eq(report_notes)
  end

  it 'carries no notice when MyEmma is disabled' do
    allow(MyEmma).to receive(:disabled?).and_return(true)

    expect_file_without_opt_ins
    expect(file.reload.notes).to eq(report_notes)
  end
end
