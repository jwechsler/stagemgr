class AddPrimaryKeyToVisitBlocksVenues < ActiveRecord::Migration[7.2]
  # Production's MySQL runs with sql_require_primary_key=1, which rejects tables
  # without a primary key. CreateVisitBlocks now builds visit_blocks_venues with
  # a composite key; this gives one to databases that ran the earlier version.
  TABLE = 'visit_blocks_venues'.freeze
  REDUNDANT_INDEX = 'index_visit_blocks_venues_on_visit_block_id_and_venue_id'.freeze

  def up
    return if connection.primary_keys(TABLE).any?

    # Add the key before dropping the unique index: the visit_block_id foreign
    # key needs a leading index at all times.
    execute "ALTER TABLE #{TABLE} ADD PRIMARY KEY (visit_block_id, venue_id)"
    remove_index TABLE, name: REDUNDANT_INDEX if index_name_exists?(TABLE, REDUNDANT_INDEX)
  end

  # CreateVisitBlocks creates the table with the key from the start, so there
  # is nothing to restore.
  def down; end
end
