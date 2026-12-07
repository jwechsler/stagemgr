class MoveVenuesToLocations < ActiveRecord::Migration[7.2]
  # Every venue gets a location. Venues not flagged external share one home
  # location, named for the Default theater and carrying the address from the
  # `theater:` block of config/server.yml; each external venue gets a location
  # of its own, named after the venue. `external` is then dropped:
  # Venue#external? reads !location.home? instead.
  class MigrationLocation < ActiveRecord::Base
    self.table_name = 'locations'
  end

  class MigrationVenue < ActiveRecord::Base
    self.table_name = 'venues'
  end

  CONFIG_FACTS = %w[street_address city_state_zip pickup_window_text doors_open_minutes_before].freeze

  def up
    add_reference :venues, :location, null: true, index: true
    MigrationVenue.reset_column_information
    backfill_locations
    change_column_null :venues, :location_id, false
    add_foreign_key :venues, :locations
    remove_column :venues, :external
  end

  def down
    add_column :venues, :external, :boolean, null: false, default: false
    execute <<~SQL.squish
      UPDATE venues INNER JOIN locations ON locations.id = venues.location_id
      SET venues.external = NOT locations.home
    SQL
    remove_foreign_key :venues, :locations
    remove_reference :venues, :location, index: true
  end

  private

  def backfill_locations
    return unless MigrationVenue.exists?

    home = nil
    MigrationVenue.order(:id).each do |venue|
      location = if venue.external
                   MigrationLocation.create!(name: unique_name(venue.name.presence || "Venue #{venue.id}"))
                 else
                   home ||= create_home_location
                 end
      venue.update_columns(location_id: location.id)
    end
  end

  def create_home_location
    MigrationLocation.create!(home_facts.merge(name: unique_name(home_name), home: true))
  end

  def home_name
    select_value(<<~SQL.squish).presence || 'Home'
      SELECT name FROM theaters WHERE theater_class = 'Default' ORDER BY id LIMIT 1
    SQL
  end

  # Read the `theater:` block the same raw way TheaterInfo does.
  def home_facts
    raw = Rails.configuration.x.server_config&.[]('theater')
    return {} unless raw.respond_to?(:[])

    CONFIG_FACTS.each_with_object({}) do |key, facts|
      value = raw[key].nil? ? raw[key.to_sym] : raw[key]
      next if value.blank?

      facts[key] = key == 'doors_open_minutes_before' ? value.to_i : value.to_s
    end
  end

  # Location names are unique (case-insensitive); an external venue named the
  # same as the house would otherwise collide.
  def unique_name(base)
    name = base
    suffix = 1
    while MigrationLocation.exists?(['LOWER(name) = ?', name.downcase])
      suffix += 1
      name = "#{base} (#{suffix})"
    end
    name
  end
end
