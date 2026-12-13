# frozen_string_literal: true

# One scan attempt by an usher's phone: the audit trail of the door. Written
# once and never updated. The order is nil when the code matched no ticket.
class TicketScan < ApplicationRecord
  ADMITTED = 'admitted'
  ALREADY_ADMITTED = 'already_admitted'
  WRONG_PERFORMANCE = 'wrong_performance'
  SEE_BOX_OFFICE = 'see_box_office'
  NOT_VALID = 'not_valid'
  RESULTS = [ADMITTED, ALREADY_ADMITTED, WRONG_PERFORMANCE, SEE_BOX_OFFICE, NOT_VALID].freeze

  belongs_to :scanner_device, inverse_of: :ticket_scans
  belongs_to :order, optional: true

  validates :result, inclusion: { in: RESULTS }
  validates :scanned_at, presence: true

  scope :admitted, -> { where(result: ADMITTED) }

  def admitted?
    result == ADMITTED
  end
end
