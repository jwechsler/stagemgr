class TrgProductionAttendeeExportJob < ApplicationJob
  @queue = :report
  include Admin::ReportsHelper
  include NotifyOnCompletion
  include ReportExportPermission

  def self.perform(production_id, reporting_user_id, allow_email_exports, theater_ids = [])
    ability = reporting_user(reporting_user_id)&.ability
    p = Production.find_by(id: production_id)
    unless ability&.can?(:trg_dump, Report) && p && ability.can?(:read, p)
      return refuse_export(reporting_user_id, "the TRG list of production #{production_id.inspect}")
    end

    allow_email = allow_email_exports == true && ability.can?(:view_email, Address)
    report = TrgProductionAttendeeReport.new(p, reporting_user_id, allow_email, theater_ids: theater_ids)
    fs = report.create
    notify_user_on_completion(fs)
  end
end
