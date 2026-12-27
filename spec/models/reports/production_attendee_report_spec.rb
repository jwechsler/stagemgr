require 'rails_helper'
require Rails.root.join('spec/support/shared_examples/email_opt_in_report')

RSpec.describe ProductionAttendeeReport, type: :model do
  let(:reporting_user) { FactoryBot.create(:admin_user) }
  let(:theater)        { FactoryBot.create(:theater) }
  let(:festival)       { FactoryBot.create(:festival, name: 'Physical Theatre Festival') }

  let(:production_a) do
    FactoryBot.create(:production, theater: theater, name: 'Gravity', festival: festival)
  end
  let(:production_b) do
    FactoryBot.create(:production, theater: theater, name: 'Momentum', festival: festival)
  end

  let(:performance_a) { FactoryBot.create(:performance, production: production_a) }
  let(:performance_b) { FactoryBot.create(:performance, production: production_b) }

  let!(:order_a) do
    FactoryBot.create(:ticket_order, :for_a_single_ticket, :paid_with_credit_card,
                      performance: performance_a)
  end
  let!(:order_b) do
    FactoryBot.create(:ticket_order, :for_a_single_ticket, :paid_with_credit_card,
                      performance: performance_b)
  end

  def order_ids(report)
    report.create
    report.data.map { |row| row[:id] }
  end

  describe 'production selection' do
    it 'includes orders from every selected production' do
      report = described_class.new([production_a.id, production_b.id], false, reporting_user.id)
      expect(order_ids(report)).to contain_exactly(order_a.id, order_b.id)
    end

    it 'accepts a legacy scalar production id (Array normalization)' do
      report = described_class.new(production_a.id, false, reporting_user.id)
      expect(order_ids(report)).to contain_exactly(order_a.id)
    end
  end

  # Each theater keeps its own External ID for a patron. A theater user's file
  # has, on each row, the one kept by the theater of that row's production;
  # the file of staff has none.
  describe 'the external_id column' do
    let(:other_theater) { FactoryBot.create(:theater) }
    let(:production_c) { FactoryBot.create(:production, theater: other_theater, name: 'Inertia') }
    let(:performance_c) { FactoryBot.create(:performance, production: production_c) }
    let!(:order_c) do
      FactoryBot.create(:ticket_order, :for_a_single_ticket, :paid_with_credit_card,
                        performance: performance_c, address: order_a.address)
    end

    before do
      [[order_a.address, theater, 'EXT-A'], [order_a.address, other_theater, 'EXT-C'],
       [order_b.address, other_theater, 'EXT-OTHER']].each do |address, tag_theater, value|
        AddressTag.create!(address: address, theater: tag_theater, tag_label: AddressTag::EXTERNAL_ID,
                           tag_value: value)
      end
    end

    def external_ids(user, production_ids)
      report = described_class.new(production_ids, false, user&.id)
      allow(report).to receive(:save_report_to_filestore)
      report.create
      report.data.to_h { |row| [row[:id], row[:external_id]] }
    end

    it "is the External ID of the production's theater for a user of several theaters" do
      user = FactoryBot.create(:user, :producer, theaters: [theater, other_theater])

      expect(external_ids(user, [production_a.id])).to eq(order_a.id => 'EXT-A')
      expect(external_ids(user, [production_c.id])).to eq(order_c.id => 'EXT-C')
    end

    it "is each row's own production's theater when the file covers several productions" do
      user = FactoryBot.create(:user, :producer, theaters: [theater, other_theater])

      expect(external_ids(user, [production_a.id, production_b.id, production_c.id]))
        .to eq(order_a.id => 'EXT-A', order_b.id => '', order_c.id => 'EXT-C')
    end

    it 'is blank on a row of a theater the reporting user does not belong to' do
      user = FactoryBot.create(:user, :producer, theaters: [theater])

      expect(external_ids(user, [production_a.id, production_c.id])).to eq(order_a.id => 'EXT-A', order_c.id => '')
    end

    it 'is blank for box office staff and administrators, whatever theaters their accounts name' do
      [FactoryBot.create(:user, :box_office, theaters: [theater, other_theater]),
       FactoryBot.create(:admin_user, theaters: [theater, other_theater]),
       FactoryBot.create(:admin_user)].each do |user|
        expect(external_ids(user, [production_a.id, production_c.id]).values.uniq).to eq(['']), user.permission_level
      end
    end

    it 'is blank when the report has no reporting user' do
      expect(external_ids(nil, [production_a.id, production_c.id]).values.uniq).to eq([''])
    end

    it 'is blank when the reporting user is not on file' do
      user = FactoryBot.create(:user, :producer, theaters: [theater, other_theater])
      user.destroy

      expect(external_ids(user, [production_a.id, production_c.id]).values.uniq).to eq([''])
    end

    it "is the production's theater's for a production id given on its own" do
      user = FactoryBot.create(:user, :producer, theaters: [theater])

      expect(external_ids(user, production_a.id)).to eq(order_a.id => 'EXT-A')
    end

    it 'is blank for a patron whose only External ID is kept by another of the user\'s theaters' do
      user = FactoryBot.create(:user, :producer, theaters: [theater, other_theater])

      expect(external_ids(user, [production_b.id])).to eq(order_b.id => '')
    end

    it "leaves the theater's other tags out" do
      AddressTag.create!(address: order_b.address, theater: theater, tag_label: 'External Partner', tag_value: 'PARTNER')
      user = FactoryBot.create(:user, :producer, theaters: [theater])

      expect(external_ids(user, [production_b.id])).to eq(order_b.id => '')
    end
  end

  describe 'reserved-seating column' do
    it 'omits the seat_assignments column for general-admission productions' do
      report = described_class.new([production_a.id, production_b.id], false, reporting_user.id)
      expect(report.headers).not_to include(:seat_assignments)
    end
  end

  describe 'export filename' do
    it 'uses the single production name unchanged' do
      report = described_class.new([production_a.id], false, reporting_user.id)
      expect(report.send(:export_filename)).to eq("Gravity-attendees-#{reporting_user.id}.csv")
    end

    it 'uses the shared festival name when all productions share one festival' do
      report = described_class.new([production_a.id, production_b.id], false, reporting_user.id)
      expect(report.send(:export_filename))
        .to eq("Physical_Theatre_Festival-attendees-#{reporting_user.id}.csv")
    end

    it 'falls back to a generic label for productions without a shared festival' do
      loose = FactoryBot.create(:production, theater: theater, name: 'Solo')
      report = described_class.new([production_a.id, loose.id], false, reporting_user.id)
      expect(report.send(:export_filename)).to eq("selected-productions-attendees-#{reporting_user.id}.csv")
    end
  end

  it_behaves_like 'a report that goes on without MyEmma' do
    let(:report) { described_class.new([production.id], false, reporting_user.id) }
    let(:opted_in_column) { 'opted_in_for_email' }
    let(:email_column) { 'email' }
    let(:report_notes) { 'Report' }
  end
end
