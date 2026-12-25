class AudienceCohortExport < ReportExport
  @queue = :report

  def self.perform(target_production_id, comparison_theater_ids, segment_key,
                   window_label, allow_email_export, theater_ids,
                   reporting_user_id)
    user = reporting_user(reporting_user_id)
    unless user && permitted?(user, target_production_id, comparison_theater_ids, segment_key, window_label)
      return refuse_export(reporting_user_id, "cohort #{segment_key.inspect} of production #{target_production_id.inspect}")
    end

    report = AudienceCohortReport.new(
      target_production_id, comparison_theater_ids, segment_key,
      window_label, allow_email_export && user.ability.can?(:view_email, Address), theater_ids, reporting_user_id
    )
    send_report(report)
  end

  # The same tests Admin::AnalysisController#audience_export makes before it
  # queues the export: a known cohort, facility-wide cohorts for
  # administrators only, and a target show, comparison theaters and previous
  # show the user may read.
  def self.permitted?(user, target_production_id, comparison_theater_ids, segment_key, window_label)
    ability = user.ability
    return false unless ability.can?(:perform_analysis, Analysis)
    return false unless AudienceAnalysis.known_segment?(segment_key, window_label)
    return false if AudienceAnalysis.facility_segment?(segment_key) && !user.is_administrator?

    theater_ids = Array(comparison_theater_ids).map(&:to_i).uniq
    return false unless Theater.accessible_by(ability, :read).where(id: theater_ids).count == theater_ids.size

    production_ids = [target_production_id.to_i, AudienceAnalysis.previous_production_id(segment_key)].compact.uniq
    Production.accessible_by(ability, :read).where(id: production_ids).count == production_ids.size
  end
end
