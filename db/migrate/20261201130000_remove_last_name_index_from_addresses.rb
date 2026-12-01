class RemoveLastNameIndexFromAddresses < ActiveRecord::Migration[7.2]
  # Redundant: index_addresses_on_last_name_and_first_name serves every last_name-prefix lookup.
  def change
    remove_index :addresses, column: :last_name, name: 'index_addresses_on_last_name'
  end
end
