class AddTheaterAddressIndexesToOrdersAndAddressTags < ActiveRecord::Migration[7.2]
  # Order lists and patron lookups by theater read (theater_id, address_id)
  # from both tables. ALGORITHM = INPLACE builds each index without copying
  # the table, and makes the statement stop instead of falling back to a copy.
  def change
    add_index :orders, %i[theater_id address_id],
              name: 'index_orders_on_theater_id_and_address_id', algorithm: :inplace
    add_index :address_tags, %i[theater_id address_id],
              name: 'index_address_tags_on_theater_id_and_address_id', algorithm: :inplace
  end
end
