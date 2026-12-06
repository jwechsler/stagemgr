require 'rails_helper'

RSpec.describe AddressesOrdersDatatable do
  let(:admin) { FactoryBot.create(:admin_user) }

  # A DataTables request as the address page's order history sends it.
  let(:params) do
    columns = %w[order created status description amount].each_with_index.to_h do |column, i|
      [i.to_s, { data: column, name: '', searchable: 'true', orderable: 'true',
                 search: { value: '', regex: 'false' } }]
    end
    ActionController::Parameters.new(draw: '1', start: '0', length: '10', columns: columns,
                                     order: { '0' => { column: '0', dir: 'desc' } },
                                     search: { value: '', regex: 'false' })
  end

  # Rails 7.1 ignores Time#to_s(:default), so a bare call would print
  # "2026-11-30 12:00:00 -0600"; the history must keep showing MM/DD/YYYY.
  it 'shows the order created date as MM/DD/YYYY' do
    order = FactoryBot.create(:ticket_order)
    order.update_columns(created_at: Time.current.change(hour: 12))

    rows = described_class.new(params, current_user: admin, address: order.address).as_json[:data]

    expect(rows.pluck(:DT_RowId)).to eq([order.id.to_s])
    expect(rows.first[:created]).to eq(order.reload.created_at.strftime('%m/%d/%Y'))
    expect(rows.first[:created]).to match(%r{\A\d{2}/\d{2}/\d{4}\z})
  end
end
