class ProductionAttendeeExport < ReportExport
  @queue = :report

  # production_ids may be a single id (legacy scalar jobs) or an array. The
  # report covers those of them the reporting user may read, and carries
  # patron email only for a user who may view email in exports.
  def self.perform(production_ids, export_emails_allowed, reporting_user_id)
    ability = reporting_user(reporting_user_id)&.ability
    permitted_ids = permitted_production_ids(ability, production_ids)
    if permitted_ids.empty?
      return refuse_export(reporting_user_id, "attendees of productions #{Array(production_ids).inspect}")
    end

    export_emails = export_emails_allowed && ability.can?(:view_email, Address)
    report = ProductionAttendeeReport.new(permitted_ids, export_emails, reporting_user_id)
    send_report(report)
  end

  def self.permitted_production_ids(ability, production_ids)
    return [] unless ability&.can?(:order_dump, Report)

    Production.accessible_by(ability, :read).where(id: Array(production_ids)).order(:id).pluck(:id)
  end
end
