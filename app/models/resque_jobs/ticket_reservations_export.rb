class TicketReservationsExport < ReportExport
  @queue = :report

  # Arguments are order ids and the user id only: never a printer or its
  # service URL, which can carry a password.
  def self.perform(order_ids, reporting_user_id)
    send_report(TicketReservationsReport.new(order_ids, reporting_user_id))
  end
end
