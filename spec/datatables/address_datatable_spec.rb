require 'rails_helper'
require Rails.root.join('spec/support/hostile_text')

RSpec.describe AddressDatatable do
  include HostileText

  let(:admin) { FactoryBot.create(:admin_user) }
  let(:address) { FactoryBot.create(:address) }

  let(:params) do
    columns = %w[id full_name email visits description].each_with_index.to_h do |column, i|
      [i.to_s, { data: column, name: '', searchable: 'false', orderable: 'true',
                 search: { value: '', regex: 'false' } }]
    end
    ActionController::Parameters.new(draw: '1', start: '0', length: '10', columns: columns,
                                     order: { '0' => { column: '1', dir: 'asc' } },
                                     search: { value: '', regex: 'false' })
  end

  def row
    rows = described_class.new(params, current_user: admin).as_json[:data]
    rows.find { |candidate| candidate[:id].to_s == address.id.to_s }
  end

  it 'sends a hostile name and email as text' do
    address.update_columns(full_name: HostileText::HOSTILE, email: HostileText::HOSTILE)

    expect_inert(row[:full_name])
    expect_inert(row[:email])
  end

  it 'sends ordinary punctuation escaped once' do
    address.update_columns(full_name: HostileText::ORDINARY, email: HostileText::ORDINARY)

    expect_escaped_once(row[:full_name])
    expect_escaped_once(row[:email])
  end
end
