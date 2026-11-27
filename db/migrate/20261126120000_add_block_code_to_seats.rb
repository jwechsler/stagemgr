class AddBlockCodeToSeats < ActiveRecord::Migration[6.1]
  # Seats sharing a block code on a map form a wheelchair block (overflow
  # seats held while a wheelchair seat in the block is in use).
  #
  # seats.feature becomes a fixed set (wheelchair, removable, overflow or
  # NULL). Until now it was free text set only by CSV import ("Accessible",
  # "Wheelchair accessible", "wheelchair"), every value meaning a wheelchair
  # position, so each non-blank value becomes 'wheelchair'. Removable and
  # overflow seats are tagged afterwards in the editor.
  def up
    add_column :seats, :block_code, :string

    execute "UPDATE seats SET feature = NULL WHERE TRIM(feature) = ''"
    execute "UPDATE seats SET feature = 'wheelchair' WHERE feature IS NOT NULL"
  end

  # The original feature spellings are not restored.
  def down
    remove_column :seats, :block_code
  end
end
