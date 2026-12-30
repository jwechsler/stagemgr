class NotificationMailer < ActionMailer::Base
  helper ApplicationHelper

  layout 'notification_mailer'

  # Reserved seating also lists the seats OverflowHold has held in the blocks
  # of the order's wheelchair spaces (overflow seats or substitutes) and the
  # patron seats it would have needed (the block had no free seat to give
  # up); general admission has no
  # seats and keeps the plain request.
  def wheelchair_conversion_alert(order, recipient)
    @order = order
    @reserved_seating = order.performance.production.has_reserved_seating?
    @wheelchair_locations = wheelchair_locations(order, &:wheelchair?)
    @transfer_locations = wheelchair_locations(order, &:transfer?)
    @held_locations = @reserved_seating ? OverflowHold.held_for(order).map { |sa| sa.seat.location }.join(', ') : ''
    @overflow_conflicts = @reserved_seating ? OverflowHold.conflicts_for(order).map { |sa| OverflowHold.conflict_line(sa) } : []
    subject = "#{order.display_code} wheelchair requested / #{order.address.full_name}"
    mail(to: recipient,
         from: Rails.configuration.x.email_address['software_address'],
         subject: subject,
         tag: 'Wheelchair request')
  end

  def suspension_alert(order, recipient, _action_by = nil)
    @order = order

    subject = "#{order.display_code.titlecase} payments suspended / #{order.address.full_name}"
    mail(to: recipient,
         from: Rails.configuration.x.email_address['software_address'],
         subject: subject,
         tag: 'Recurring Payment')
  end

  # Sent by ChargeAfterChecks#send_additional_donation_failed_alert. Each
  # failure is { amount:, theater:, reason: }; no card data is kept.
  def additional_donation_failed_alert(order, recipient, failures)
    @order = order
    @failures = failures
    mail(to: recipient,
         from: Rails.configuration.x.email_address['software_address'],
         subject: "Additional donation not processed / Order #{order.id} / #{order.address.full_name}",
         tag: 'Donation Not Processed')
  end

  # Queued by TicketOrder#create_notify_refund_task. NotificationTask calls
  # every alert as (order, recipient), so the refunding user is read back off
  # the order's audit trail rather than passed in.
  def refunded_fulfilled_item_alert(order, recipient)
    @order = order
    @refunded_by = refunded_by(order)
    mail(to: recipient,
         from: Rails.configuration.x.email_address['box_office'],
         subject: "Warning: Fulfilled order #{order.id} refunded",
         tag: 'Alert')
  end

  # Sent by ExpireOneTimeMembershipsJob when memberships past expires_on could
  # not be expired. Each failure is { id:, member_code:, expires_on:, error: }.
  def membership_expiry_failed_alert(failures, recipient)
    @failures = failures
    mail(to: recipient,
         from: Rails.configuration.x.email_address['software_address'],
         subject: "#{failures.size} #{'membership'.pluralize(failures.size)} could not be expired",
         tag: 'Alert')
  end

  # Sent by NoticeDigest. digest is { sources:, limits:, lines:, weekly: }:
  # its Source and Limit rows, and the matching log lines, attached as text.
  def notice_digest(recipient, digest)
    @sources, @limits, @weekly = digest.values_at(:sources, :limits, :weekly)
    attachments['reports.txt'] = { mime_type: 'text/plain; charset=utf-8', content: digest[:lines].join("\n") }
    fresh = @sources.count(&:fresh)
    title = @weekly ? 'Weekly browser policy summary' : 'New browser policy reports'
    mail(to: recipient,
         from: Rails.configuration.x.email_address['software_address'],
         subject: "#{title} / #{fresh} new #{'source'.pluralize(fresh)}",
         tag: 'Notice Digest')
  end

  # Sent by DeactivateIdleUsers a month before it deactivates the account.
  def inactivity_warning(user, deactivates_on)
    @user = user
    @deactivates_on = deactivates_on
    @house_name = Theater.default_theater.name
    mail(to: user.email,
         from: Rails.configuration.x.email_address['software_address'],
         subject: "Your #{@house_name} ticketing account will be deactivated on " \
                  "#{deactivates_on.to_formatted_s(:long)}",
         tag: 'Inactivity Warning')
  end

  def file_generated(filestore)
    return if filestore.datafile.nil?

    @filestore = filestore
    attachments[filestore.file_name] = {
      mime_type: filestore.datafile.content_type,
      content: filestore.datafile.download
    }
    mail(to: filestore.user.email,
         from: Rails.configuration.x.email_address['software_address'],
         subject: 'Your download is ready',
         tag: 'File Generation Complete')
  end

  # Sent by LglDonorImport every time an import finishes. counts is the job's
  # outcome tally; result_file is the FileStore listing the rows with errors,
  # or nil when no row had one.
  def donor_levels_imported(filestore, counts, result_file = nil)
    @filestore = filestore
    @counts = Hash.new(0).merge(counts)
    @error_count = LglDonorImport.error_count(@counts)
    @result_file = result_file
    if result_file
      attachments[result_file.file_name] = {
        mime_type: result_file.datafile.content_type,
        content: result_file.datafile.download
      }
    end
    mail(to: filestore.user.email,
         from: Rails.configuration.x.email_address['software_address'],
         subject: 'Donor levels import complete',
         tag: 'Donor Levels Import')
  end

  def broadcast_log_generated(filestore, recipient_email)
    return unless filestore.datafile.attached?

    @filestore = filestore
    attachments[filestore.file_name] = {
      mime_type: filestore.datafile.content_type,
      content: filestore.datafile.download
    }
    mail(to: recipient_email,
         from: Rails.configuration.x.email_address['software_address'],
         subject: 'Broadcast Email Log Ready',
         tag: 'Broadcast Log')
  end

  private

  # Username on the audit that moved the order to REFUNDED; audits written
  # outside a signed-in request carry no user.
  def refunded_by(order)
    refund_audit = order.audits.reorder(version: :desc).detect do |audit|
      Array(audit.audited_changes['status']).last == Order::REFUNDED
    end
    refund_audit&.user&.username || 'an unrecorded user'
  end

  # The order's seats matching the block (remains in, or transfers from, a
  # wheelchair), as "A-06, A-07".
  def wheelchair_locations(order, &)
    return '' unless @reserved_seating

    order.seats.select(&).map { |sa| sa.seat.location }.sort.join(', ')
  end
end
