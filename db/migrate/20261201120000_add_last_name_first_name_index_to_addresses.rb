class AddLastNameFirstNameIndexToAddresses < ActiveRecord::Migration[7.2]
  # The admin orders listing sorts its Name column by last name, then first
  # name, then address id. InnoDB appends the primary key to every secondary
  # index, so this index carries all three and MySQL can walk it for a page
  # of that sort (either direction) instead of filesorting every address.
  def change
    add_index :addresses, %i[last_name first_name]
  end
end
