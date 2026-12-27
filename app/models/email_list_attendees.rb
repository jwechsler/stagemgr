# Who has opted in to some productions' email lists, read from their MyEmma
# attendee groups:
#
#   members_by_email      { email_downcased => MyEmma::Member }
#   unreadable_group_ids  the groups MyEmma did not give, whose members are
#                         missing from members_by_email
#
# Reading never raises, so an attendee export can go on without MyEmma.
EmailListAttendees = Data.define(:members_by_email, :unreadable_group_ids) do
  # Union of the attendee groups of many productions. No members when MyEmma is
  # disabled or no production resolves to a group id. Dedupes Emma group ids so
  # each group is fetched once even when several productions share a
  # theater-level fallback group (see Production#use_myemma_attendee_group).
  def self.for_productions(productions)
    return new if MyEmma.disabled?

    group_ids = Array(productions).filter_map { |p| p&.use_myemma_attendee_group.presence }.uniq
    members_by_group = group_ids.index_with { |group_id| group_members(group_id) }
    members = members_by_group.values.compact.flatten.reject { |member| member.email.nil? }
    new(members_by_email: members.index_by { |member| member.email.downcase },
        unreadable_group_ids: group_ids.select { |group_id| members_by_group[group_id].nil? })
  end

  # A group's members; none when Emma answers that it has no such group (404);
  # nil when the group could not be read (any other answer, a network error, or
  # an error in place of the member list). Makes the request itself because
  # Group.find builds the same empty Group from every error answer and does not
  # give the status. An error's message can quote Emma's answer, so only its
  # class is logged.
  def self.group_members(group_id)
    MyEmma::Group.set_http_values
    response = MyEmma::Group.get("/groups/#{group_id}")
    return MyEmma::Group.new(response).members if response.code == Rack::Utils.status_code(:ok)

    if response.code == Rack::Utils.status_code(:not_found)
      Rails.logger.warn("[MyEmma] attendee group #{group_id} not found in Emma; treating it as having no members")
      return []
    end

    Rails.logger.error("[MyEmma] could not read attendee group #{group_id} (HTTP #{response.code})")
    nil
  rescue StandardError => e
    Rails.logger.error("[MyEmma] could not read attendee group #{group_id} (#{e.class})")
    nil
  end
  private_class_method :group_members

  def initialize(members_by_email: {}, unreadable_group_ids: [])
    super
  end

  def unavailable?
    unreadable_group_ids.any?
  end
end
