require 'rails_helper'

# Order lists and patron lookups by theater read (theater_id, address_id)
# from orders and address_tags; each table carries a composite index in that
# column order.
RSpec.describe 'Theater and address indexes' do
  let(:connection) { ActiveRecord::Base.connection }

  %w[orders address_tags].each do |table|
    it "indexes #{table} on theater_id then address_id" do
      index = connection.indexes(table).find { |i| i.name == "index_#{table}_on_theater_id_and_address_id" }

      expect(index).to be_present
      expect(index.columns).to eq(%w[theater_id address_id])
      expect(index.unique).to be(false)
    end
  end

  it 'keeps the single-column indexes the composites sit beside' do
    expect(connection.index_exists?(:orders, :address_id, name: 'address_owns_orders')).to be(true)
    expect(connection.index_exists?(:address_tags, :address_id, name: 'address_tags_to_address')).to be(true)
    expect(connection.index_exists?(:address_tags, :theater_id, name: 'address_tags_to_theater')).to be(true)
  end
end
