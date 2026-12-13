# How patrons holding a ticket of this class attend the performance. Shared by
# TicketClass, DefaultTicketClass (DefaultTicketClass#to_hash copies the string
# verbatim onto new productions) and ResourcedTicketClass (shadow_attributes
# copies it onto every shadow row).
#
# - in_person (default, "Digital/Physical"): a physical visit; the ticket is
#   digital where the venue offers it, else paper.
# - physical_only ("Physical Only"): a physical visit whose paper ticket is
#   picked up at the box office; never sent as a digital ticket (for example,
#   tickets that need an ID check).
#   Both attend in person and are the only modes that print a ticket. Add-ons
#   used at the venue (drink vouchers) are in-person classes that don't hold
#   seats: they print but aren't counted as tickets.
# - virtual: streaming access; no printed ticket, no visit/pickup email copy
# - other: not a ticket for the patron (e.g. a tablet reservation the house
#   handles); never prints and never counts toward any ticket total
#
# The raw strings stay inside this module: ask attended_in_person? (never the
# generated admission_in_person?, which is true for in_person alone),
# physical_only? or the attended_in_person scope.
module TicketAdmission
  extend ActiveSupport::Concern

  ADMISSIONS = { in_person: 'in_person', physical_only: 'physical_only',
                 virtual: 'virtual', other: 'other' }.freeze

  # The admission values whose patrons attend the performance in person.
  IN_PERSON_ADMISSIONS = ADMISSIONS.values_at(:in_person, :physical_only).freeze

  # Staff-facing label for each admission value, in form order.
  ADMISSION_LABELS = { in_person: 'Digital/Physical', physical_only: 'Physical Only',
                       virtual: 'Virtual', other: 'Other' }.freeze

  included do
    enum :admission, ADMISSIONS, prefix: true

    scope :attended_in_person, -> { where(admission: IN_PERSON_ADMISSIONS) }
  end

  # [label, value] pairs for the admission select.
  def self.admission_options
    ADMISSION_LABELS.map { |key, label| [label, ADMISSIONS.fetch(key)] }
  end

  # Staff-facing label for a stored admission value.
  def self.admission_label(value)
    key = ADMISSIONS.key(value.to_s)
    key && ADMISSION_LABELS.fetch(key)
  end

  # Patrons attend in person (Digital/Physical or Physical Only).
  def attended_in_person?
    IN_PERSON_ADMISSIONS.include?(admission)
  end

  # Paper ticket picked up at the box office, never a digital ticket.
  def physical_only?
    admission_physical_only?
  end

  def prints_ticket?
    attended_in_person?
  end

  # Whether this class counts toward an order's tickets of the given mode
  # ('in_person', 'virtual' or 'other'); 'in_person' covers every
  # in-person admission.
  def admission_counts_as?(mode)
    return attended_in_person? if mode.to_s == ADMISSIONS[:in_person]

    admission == mode.to_s
  end

  def admission_label
    TicketAdmission.admission_label(admission)
  end
end
