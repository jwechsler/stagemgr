class ClearAdministratorFlagOnBoxOfficeUsers < ActiveRecord::Migration[7.2]
  # A user has one role. A user saved with both the Box Office and the
  # Administrator flag has always worked as Box Office, so keep that role and
  # clear the other flag: nobody's access changes. Plain SQL, no models or
  # callbacks, updated_at untouched. The ids changed are logged.
  def up
    ids = select_values('SELECT id FROM users WHERE is_box_office_user = 1 AND is_administrator = 1 ORDER BY id')
    message = "Cleared is_administrator on #{ids.size} Box Office user(s): ids #{ids.inspect}"
    say message
    Rails.logger.info("[#{self.class.name}] #{message}")
    return if ids.empty?

    execute("UPDATE users SET is_administrator = 0 WHERE id IN (#{ids.map(&:to_i).join(', ')})")
  end

  # The users changed cannot be told apart from other Box Office users
  # afterwards, so there is nothing safe to undo.
  def down; end
end
