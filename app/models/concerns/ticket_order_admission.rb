# How a TicketOrder's patrons attend, derived from each line's ticket class
# admission mode (see TicketAdmission). Drives printing (only in-person tickets
# print) and the visit/pickup copy in patron emails.
module TicketOrderAdmission
  extend ActiveSupport::Concern

  # Tickets (not seats) in classes of the given admission mode
  # ('in_person', 'virtual' or 'other'); 'in_person' counts every in-person
  # admission (see TicketAdmission#admission_counts_as?). App code asks
  # in_person_ticket_count or virtual_ticket_count instead.
  def admission_ticket_count(mode)
    ticket_line_items.select { |li| li.ticket_class&.admission_counts_as?(mode) }
                     .sum { |li| li.ticket_count.to_i }
  end

  # Tickets in any in-person class (Digital/Physical or Physical Only).
  def in_person_ticket_count
    admission_ticket_count(TicketAdmission::ADMISSIONS[:in_person])
  end

  # Tickets in virtual (streaming) classes.
  def virtual_ticket_count
    admission_ticket_count(TicketAdmission::ADMISSIONS[:virtual])
  end

  # Tickets that admit someone to the performance: seat-holding in-person
  # tickets plus virtual ones. In-person classes that don't hold seats are
  # add-ons (drink vouchers) and 'other' classes are not tickets at all, so
  # neither counts. The ticket total in patron emails.
  def attending_ticket_count
    box_office_ticket_count + virtual_ticket_count
  end

  # In-person tickets that hold seats: what waits at the box office for pickup.
  def box_office_ticket_count
    ticket_line_items.select { |li| li.ticket_class&.attended_in_person? && li.ticket_class.holds_seats? }
                     .sum { |li| li.ticket_count.to_i }
  end

  def attends_in_person?
    in_person_ticket_count.positive?
  end

  def includes_virtual?
    virtual_ticket_count.positive?
  end

  # PrintBatchJob fulfills orders without any (e.g. streaming-only) without
  # sending them to tktprint.
  def contains_printable_tickets?
    attends_in_person?
  end
end
