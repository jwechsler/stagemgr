# Nightly: emails staff accounts nobody has signed in to for 11 months, then
# marks them Inactive on the date that email gave (a month later, so 12 months
# idle). An account is never deactivated without the warning: one already past
# 12 months when first seen still gets its month. Signing in cancels a pending
# deactivation (User#cancel_pending_deactivation). Administrators are exempt.
# Scheduled in config/schedule.yml.
class DeactivateIdleUsers
  @queue = :maintenance

  include LoggedJob

  # Returns { warned:, deactivated:, failed: } counts.
  def self.perform
    deactivated = deactivate
    outcomes = User.due_for_inactivity_warning.find_each.map { |user| warn_user(user) }
    counts = { warned: outcomes.count(true), deactivated: deactivated, failed: outcomes.count(false) }
    Rails.logger.info("DeactivateIdleUsers: #{counts.inspect}")
    counts
  end

  # update_all repeats the scope's conditions in the UPDATE, so someone who
  # signs in while the job runs is left alone, and a legacy row that no longer
  # passes validation is still deactivated.
  def self.deactivate
    User.due_for_deactivation.ids.count do |id|
      updated = User.due_for_deactivation.where(id: id)
                    .update_all(status: User::INACTIVE, deactivates_on: nil, updated_at: Time.current)
      Rails.logger.info("DeactivateIdleUsers: deactivated user #{id}") if updated.positive?
      updated.positive?
    end
  end

  # The date is saved only once the mail is sent, so an account whose warning
  # failed is tried again the next night. An address Postmark has stopped
  # delivering to (it bounced before) will never get a warning; its date is
  # saved anyway, or an abandoned account would stay open forever.
  def self.warn_user(user)
    deactivates_on = Date.current + User::INACTIVITY_WARNING_PERIOD
    begin
      NotificationMailer.inactivity_warning(user, deactivates_on).deliver_now
    rescue Postmark::InactiveRecipientError => e
      Rails.logger.warn("DeactivateIdleUsers: user #{user.id} cannot be emailed: #{e.class}")
    end
    User.due_for_inactivity_warning.where(id: user.id).update_all(deactivates_on: deactivates_on)
    true
  rescue StandardError => e
    Rails.logger.error("DeactivateIdleUsers: could not warn user #{user.id}: #{e.class}: #{e.message}")
    false
  end
  private_class_method :deactivate, :warn_user
end
