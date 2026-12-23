class AddDeactivatesOnToUsers < ActiveRecord::Migration[7.2]
  # The deactivation date an inactivity warning promised the user. Nil means
  # no warning is outstanding.
  def change
    add_column :users, :deactivates_on, :date
  end
end
