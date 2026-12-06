class MembershipDatatable < DatatableBase
  # Statuses in business priority: the status sort order and the order of the
  # index page's status filter buttons.
  STATUS_PRIORITY = [
    Membership::ACTIVE, Membership::SUSPENDED, Membership::CANCELED, Membership::PENDING, Membership::EXPIRED
  ].freeze
  STATUS_PRIORITY_SQL = "FIELD(memberships.status, #{STATUS_PRIORITY.map { |status| "'#{status}'" }.join(', ')})".freeze
  # Membership start: Stripe subscription start when present, else member_since
  # — same COALESCE the usage reports use.
  START_SQL = 'COALESCE(memberships.start_date, memberships.member_since)'.freeze
  END_SQL = "CASE WHEN memberships.status = '#{Membership::ACTIVE}' THEN %{today} " \
            'ELSE memberships.ended_at END'.freeze
  # Membership#duration_months in SQL; %{today} is the quoted Date.current, so
  # "today" follows the app's time zone rather than the database's. NULL (no
  # end date) passes through GREATEST as NULL.
  DURATION_SQL = "GREATEST(0, (YEAR(#{END_SQL}) * 12 + MONTH(#{END_SQL})) - " \
                 "(YEAR(#{START_SQL}) * 12 + MONTH(#{START_SQL})) + " \
                 "(DAY(#{END_SQL}) > DAY(#{START_SQL})))".freeze
  # The member column shows and searches full_name (first name first) but
  # sorts by last name, then first name, as the admin orders table does.
  MEMBER_SORT_SQL = ['addresses.last_name', 'addresses.first_name'].freeze
  # Final tiebreak on every sort, so LIMIT/OFFSET pages never repeat or drop
  # a row among ties (hundreds of memberships share a status).
  TIEBREAK_SQL = 'memberships.id'.freeze

  def view_columns
    @view_columns ||= {
      member_code: { source: 'Membership.member_code', cond: :start_with },
      offer: { source: 'MembershipOffer.name' },
      member: { source: 'Address.full_name', cond: filter_by_name }, # sorted by MEMBER_SORT_SQL
      status: { source: 'Membership.status' },
      start: { source: 'Membership.member_since', searchable: false },
      membership_end: { source: 'Membership.ended_at', searchable: false },
      # Not searchable and sorted by DURATION_SQL, so the source is never queried.
      duration: { source: 'Membership.ended_at', searchable: false },
      actions: { searchable: false, orderable: false }
    }
  end

  def data
    records.map do |record|
      decorated = record.decorate
      {
        member_code: decorated.member_code,
        offer: decorated.offer_label,
        member: decorated.member_name,
        status: record.status,
        start: decorated.start_date_display,
        membership_end: decorated.membership_end,
        duration: record.duration_months,
        actions: decorated.dt_actions,
        DT_RowId: record.id
      }
    end
  end

  private

  def get_raw_records
    filter_by_status(
      Membership.accessible_by(current_user.ability)
                .includes(:membership_offer, :address)
                .references(:membership_offer, :address)
    )
  end

  # The index page's status filter; blank or unknown means every status.
  def filter_by_status(scope)
    status = params[:status]
    Membership::RECURRING_STATUSES.include?(status) ? scope.where(status: status) : scope
  end

  # Replaces the gem's sort: each sorted column yields one or more ORDER BY
  # terms (custom SQL for status priority, coalesced start, duration and
  # last-then-first member name; the column's own sort otherwise), and
  # memberships.id in the first sort's direction always ends the list.
  # The terms are Arel ordering nodes, not one order string: Rails 7.2 reads
  # a table named in an order string as an association reference and can
  # re-alias the eager-loaded joins, but it does not scan nodes over raw SQL.
  def sort_records(records)
    orders = datatable.orders.select { |order| order.column&.orderable? }
    terms = orders.flat_map do |order|
      sort_sql(order.column).map { |sql| ordering(sql, order.direction) }
    end
    records.order(terms + [ordering(TIEBREAK_SQL, orders.first&.direction)])
  end

  def sort_sql(column)
    case column.data
    when 'status' then [STATUS_PRIORITY_SQL]
    when 'start' then [START_SQL]
    when 'duration' then [format(DURATION_SQL, today: Membership.with_connection { |c| c.quote(Date.current) })]
    when 'member' then MEMBER_SORT_SQL
    else [column.sort_query]
    end
  end

  def ordering(sql, direction)
    node = Arel.sql(sql)
    direction == AjaxDatatablesRails::Datatable::SimpleOrder::DIRECTION_DESC ? node.desc : node.asc
  end
end
