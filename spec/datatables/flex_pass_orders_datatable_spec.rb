require 'rails_helper'

RSpec.describe FlexPassOrdersDatatable do
  let(:admin) { FactoryBot.create(:admin_user) }

  # A DataTables request as the flex pass order page's Order History sends it.
  let(:params) do
    columns = %w[order created description amount status].each_with_index.to_h do |column, i|
      [i.to_s, { data: column, name: '', searchable: 'true', orderable: 'true',
                 search: { value: '', regex: 'false' } }]
    end
    ActionController::Parameters.new(draw: '1', start: '0', length: '10', columns: columns,
                                     order: { '0' => { column: '0', dir: 'desc' } },
                                     search: { value: '', regex: 'false' })
  end

  it 'returns an empty history, not an error, when the order has no flex pass' do
    json = described_class.new(params, current_user: admin, flex_pass: nil).as_json

    expect(json[:data]).to eq([])
    expect(json[:recordsTotal]).to eq(0)
  end

  # Rails 7.1 ignores Time#to_s(:default), so a bare call would print
  # "2026-11-30 12:00:00 -0600"; the history must keep showing MM/DD/YYYY.
  it 'shows the order created date as MM/DD/YYYY' do
    allow(Resque).to receive(:enqueue_in)
    flex_pass = FactoryBot.create(:flex_pass_order).flex_pass_line_item.flex_pass
    redeemed = FactoryBot.create(:ticket_order)
    redeemed.update_columns(created_at: Time.current.change(hour: 12))
    FactoryBot.create(:flex_pass_payment, order: redeemed, flex_pass: flex_pass, number_of_tickets: 1)

    rows = described_class.new(params, current_user: admin, flex_pass: flex_pass).as_json[:data]

    expect(rows.pluck(:DT_RowID)).to eq([redeemed.id.to_s])
    expect(rows.first[:created]).to eq(redeemed.reload.created_at.strftime('%m/%d/%Y'))
    expect(rows.first[:created]).to match(%r{\A\d{2}/\d{2}/\d{4}\z})
  end
end
