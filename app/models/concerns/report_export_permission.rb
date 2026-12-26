# A queued export checks again, when it runs, that the reporting user may have
# what it was asked for: the job's arguments say who asked, and the answer is
# worked out from that user's current permissions. An export that fails the
# check builds no file and sends no notification.
module ReportExportPermission
  extend ActiveSupport::Concern

  module ClassMethods
    # The reporting user, or nil when no such user exists any more.
    def reporting_user(reporting_user_id)
      User.find_by(id: reporting_user_id)
    end

    # Records that an export was not built. Returns nil, as a job's perform
    # does when it has nothing to hand back.
    def refuse_export(reporting_user_id, subject)
      Rails.logger.warn("#{name}: no file built, user #{reporting_user_id.inspect} may not export #{subject}")
      nil
    end
  end
end
