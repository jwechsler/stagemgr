# What a patron needs to know about visiting the place an order's performance
# is at: the venue's location (address, pickup point, doors) and the active
# visit blocks that apply to the venue, in order. Built for order mail.
class VisitInformation
  attr_reader :venue

  def self.for(order)
    new(order.performance.production.venue)
  end

  def initialize(venue)
    @venue = venue
  end

  def location
    venue&.location
  end

  def blocks
    @blocks ||= venue ? VisitBlock.for_venue(venue).to_a : []
  end

  # Where tickets wait. A production with no venue (legacy data) falls back
  # to the column default.
  def pickup_point
    location&.pickup_point || Location.column_defaults['pickup_point']
  end

  def any?
    blocks.any? || location&.full_address.present?
  end
end
