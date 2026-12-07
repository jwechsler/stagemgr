class CreateLocations < ActiveRecord::Migration[7.2]
  # A location is a physical building. Venues (the spaces inside it) belong to
  # one, and its address, pickup point and visit information apply to them all.
  def change
    create_table :locations do |t|
      t.string :name, null: false
      t.string :street_address
      t.string :city_state_zip
      t.string :pickup_point, null: false, default: 'box office'
      t.string :pickup_window_text
      t.integer :doors_open_minutes_before
      t.boolean :home, null: false, default: false
      t.timestamps
      # The 0900_ai_ci collation compares case-insensitively, matching the model.
      t.index :name, unique: true
    end
  end
end
