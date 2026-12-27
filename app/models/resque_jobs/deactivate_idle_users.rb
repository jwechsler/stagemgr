# Nightly: emails staff accounts nobody has signed in to for 11 months, then
# marks them Inactive on the date that email gave (a month later, so 12 months
# idle). An account is never deactivated without the warning: one already past
# 12 months when first seen still gets its month. Signing in cancels a pending
# deactivation (User#cancel_pending_deactivation). Administrators are exempt.
# Scheduled in config/schedule.yml.
class DeactivateIdleUsers
  @queue = :maintenance

  include LoggedJob

  # The rule Address validates its email with (`email: true`).
  EMAIL_FORMAT = ValidatesFormattingOf::Method.find(:email).regex
  private_constant :EMAIL_FORMAT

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

  # The date is saved once the mail is sent, and also when no mail can ever reach
  # the account: its own address is malformed, or Postmark has stopped delivering
  # to it. Without a date such an account would stay open forever. After any other
  # failure no date is saved, so the account is tried again the next night. That
  # includes Postmark calling the request invalid, which can be the fault of the
  # From address and says nothing about the user's.
  def self.warn_user(user)
    deactivates_on = Date.current + User::INACTIVITY_WARNING_PERIOD
    send_warning(user, deactivates_on)
    User.due_for_inactivity_warning.where(id: user.id).update_all(deactivates_on: deactivates_on)
    true
  rescue StandardError => e
    Rails.logger.error("DeactivateIdleUsers: could not warn user #{user.id}: #{e.class}")
    false
  end

  # Logs the error's class only: its message can contain the address.
  def self.send_warning(user, deactivates_on)
    unless user.email.to_s.strip.match?(EMAIL_FORMAT)
      Rails.logger.warn("DeactivateIdleUsers: user #{user.id} cannot be emailed: malformed address")
      return
    end

    NotificationMailer.inactivity_warning(user, deactivates_on).deliver_now
  rescue Postmark::InactiveRecipientError => e
    Rails.logger.warn("DeactivateIdleUsers: user #{user.id} cannot be emailed: #{e.class}")
  end
  private_class_method :deactivate, :warn_user, :send_warning
end
