# What a patron needs to know about visiting the place an order's performance
# is at: the venue's location (address, pickup point, doors) and the visit
# blocks that apply to the venue, in order. Built for order mail.
#
# The digital ticket block is kept apart from the others: it prints under the
# ticket summary of a digital order, never in the "About your visit" list.
#
# An order with no performance (membership, flex pass, donation) gets an
# instance with no venue: no location, no blocks.
class VisitInformation
  attr_reader :venue

  def self.for(order)
    performance = order.performance if order.respond_to?(:performance)
    new(performance&.production&.venue)
  end

  def initialize(venue)
    @venue = venue
  end

  def location
    venue&.location
  end

  # The visit blocks for the "About your visit" list, without the digital one.
  def blocks
    partitioned_blocks.last
  end

  # The digital ticket block that applies to the venue, or nil.
  def digital_ticket_block
    partitioned_blocks.first.first
  end

  # Where tickets wait. A production with no venue (legacy data) falls back
  # to the column default.
  def pickup_point
    location&.pickup_point || Location.column_defaults['pickup_point']
  end

  delegate :any?, to: :blocks

  private

  # One query for both: [digital ticket blocks, the rest], each in order.
  def partitioned_blocks
    @partitioned_blocks ||= (venue ? VisitBlock.for_venue(venue).to_a : []).partition(&:digital_ticket?)
  end
end
