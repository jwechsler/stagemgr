class CreateVisitBlocks < ActiveRecord::Migration[7.2]
  # Ordered visit information (directions, dining, seating) a location shows
  # patrons. A block with no venues applies to every venue at its location.
  def change
    create_table :visit_blocks do |t|
      t.references :location, null: false, foreign_key: true, index: true
      t.string :title
      t.string :kind, null: false, default: 'text'
      t.text :body
      t.integer :position, null: false, default: 0
      t.timestamps
    end

    # Every table needs a primary key (production replication requires it).
    # A habtm join table never writes timestamps.
    create_table :visit_blocks_venues, primary_key: %i[visit_block_id venue_id] do |t| # rubocop:disable Rails/CreateTableWithTimestamps
      t.references :visit_block, null: false, foreign_key: true, index: false
      t.references :venue, null: false, foreign_key: true, type: :integer
    end
  end
end
