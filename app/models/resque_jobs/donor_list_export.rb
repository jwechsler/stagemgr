class DonorListExport < ReportExport
  @queue = :report

  # Donations credited to one theater, for a user who may read that theater.
  def self.perform(starting_date, ending_date, theater_id, reporting_user_id, theater_ids = [])
    ability = reporting_user(reporting_user_id)&.ability
    theater = Theater.find_by(id: theater_id)
    unless ability&.can?(:donation_dump, Report) && theater && ability.can?(:read, theater)
      return refuse_export(reporting_user_id, "donations for theater #{theater_id.inspect}")
    end

    report = DonationList.new(starting_date, ending_date, theater.id, reporting_user_id, theater_ids: theater_ids)
    send_report(report)
  end
end
