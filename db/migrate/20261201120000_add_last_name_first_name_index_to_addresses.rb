class AddLastNameFirstNameIndexToAddresses < ActiveRecord::Migration[7.2]
  # The admin orders listing sorts its Name column by last name, then first
  # name. This index holds both, so that sort reads the names from the index
  # instead of from every address row, and it serves last-name lookups too.
  def change
    add_index :addresses, %i[last_name first_name]
  end
end
