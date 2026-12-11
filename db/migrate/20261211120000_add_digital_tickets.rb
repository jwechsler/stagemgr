class AddDigitalTickets < ActiveRecord::Migration[7.2]
  # Digital tickets: an order may be emailed as a QR code instead of held for
  # pickup, and a paired usher device scans it at the door. ticket_scans is
  # the audit trail of every scan attempt, including unknown codes.
  def change
    # One ALTER on the large orders table.
    change_table :orders, bulk: true do |t|
      t.boolean :digital_ticket, null: false, default: false
      t.string :ticket_token
      t.string :fulfilled_via
      t.datetime :fulfilled_at
      t.index :ticket_token, unique: true
    end

    create_table :scanner_devices do |t|
      t.string :name, null: false
      t.string :token_digest, index: { unique: true }
      t.string :pairing_code_digest, index: true
      t.datetime :pairing_expires_at
      t.datetime :last_seen_at
      t.datetime :revoked_at
      t.references :created_by, type: :integer, index: true,
                                foreign_key: { to_table: :users, on_delete: :nullify }
      t.timestamps
    end

    # Rows are never updated, so only created_at. scanned_at is the phone's
    # clock, which differs from created_at for a scan uploaded after the fact.
    # A scan outlives its order (order_id is nulled), since this is the audit trail.
    create_table :ticket_scans do |t|
      t.references :order, type: :integer, null: true, index: true, foreign_key: { on_delete: :nullify }
      t.references :scanner_device, null: false, index: true, foreign_key: true
      t.string :result, null: false
      t.datetime :scanned_at, null: false
      t.boolean :offline, null: false, default: false
      t.string :client_scan_id
      t.datetime :created_at, null: false
      t.index %i[scanner_device_id client_scan_id], unique: true
    end
  end
end
