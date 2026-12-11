class AddRequiresPickupToTicketClasses < ActiveRecord::Migration[7.2]
  # A ticket class whose tickets must be picked up as paper (an ID check at
  # the box office, for instance). An order holding one cannot be digital.
  # Mirrored on default_ticket_classes, which new productions copy.
  def change
    add_column :ticket_classes, :requires_pickup, :boolean, null: false, default: false
    add_column :default_ticket_classes, :requires_pickup, :boolean, null: false, default: false
  end
end
