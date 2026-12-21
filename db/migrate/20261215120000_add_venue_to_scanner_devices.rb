class AddVenueToScannerDevices < ActiveRecord::Migration[7.2]
  # A scanner device may be assigned to one venue and then admits only
  # tickets for productions there. Nil means every venue. venues.id is an
  # integer, so the column is too.
  def change
    add_column :scanner_devices, :venue_id, :integer
    add_index :scanner_devices, :venue_id
  end
end
