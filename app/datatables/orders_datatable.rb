class OrdersDatatable < DatatableBase
  # The status filter's extra choice: orders flagged for review and not yet
  # resolved (ReviewFlaggable). Read from the review columns alone, so the
  # listing never works out a balance per row.
  NEEDS_REVIEW = 'Needs review'.freeze

  # Columns whose sort is not their source column. The Name column's source
  # (addresses.last_first_name) is a run-together search key with no
  # separator, so sorting by it put "Aaronson, Holly" (AARONSONHOLLY) before
  # "Aaron, Sonia" (AARONSONIA). It sorts by last name, then first name.
  SORT_COLUMNS = { name: %w[addresses.last_name addresses.first_name] }.freeze

  def view_columns
    # Declare strings in this format: ModelName.column_name
    # or in aliased_join_table.column_name format
    @view_columns ||= {
      id: { source: 'Order.id' },
      code: { source: 'Performance.performance_code', cond: filter_by_code },
      # source is the filter's key only (the gem requires one; filter_by_name
      # does the matching). The sort columns are SORT_COLUMNS[:name].
      name: { source: 'Address.last_first_name', cond: filter_by_name },
      # Filter only: a row's seats are in no particular order, so the column
      # does not sort. source is the filter's key only (the gem expects one;
      # filter_by_seats does the matching).
      seats: { source: 'Seat.location', cond: filter_by_seats, use_regex: false, orderable: false },
      status: { source: 'Order.status', cond: filter_by_status },
      visits: { searchable: false, orderable: false },
      total: { searchable: false, orderable: false },
      description: { searchable: false, orderable: false },
      order_id: { searchable: false, orderable: false }
    }
  end

  def data
    records.map do |order|
      {
        id: order.decorate.id,
        code: order.decorate.display_code,
        name: order.decorate.address,
        seats: order.decorate.seats,
        status: order.decorate.status,
        visits: order.address.nil? ? 'n/a' : order.address.decorate.visits(current_user),
        total: order.decorate.total_paid,
        description: order.decorate.description_with_placed_date,
        order_id: order.id,
        DT_RowId: order.id
      }
    end
  rescue StandardError => e
    Rails.logger.error("Error generating datatable data: #{e.message}")
    [{ error: true, message: 'An error occurred while processing the datatable data. Please refresh the page.' }]
  end

  def filter_by_name
    super_proc = super
    lambda { |column, formatted_value|
      super_proc.call(column, formatted_value)
                .or(::Arel::Nodes::SqlLiteral.new('hold_under').matches("%#{formatted_value}%"))
    }
  end

  private

  # Rows for the page being drawn. The to-one tables the filters and sorts
  # name (addresses, performances) are joined; seats are preloaded in a
  # separate query so they never multiply order rows. The seats filter is a
  # subquery (filter_by_seats), so it needs no join either.
  def get_raw_records
    return order_rows(Order.none) unless current_user.present? && current_user.persisted?

    order_rows(Order.allowed_for(current_user))
  rescue StandardError => e
    Rails.logger.error("error in Orders Datatable query: #{e.message}")
    order_rows(Order.none)
  end

  def order_rows(scope)
    scope.eager_load(:address, performance: :production).preload(seats: :seat)
  end

  # Deferred join. Sorting the full eager-load (every column of orders,
  # addresses, performances and productions) made MySQL filesort 250k wide
  # rows: 2.7 s for a Name sort. Picking the page's ids from a narrow join
  # sorts only the few columns the sort names (see tiebreaker for what a
  # Name sort costs), and only that page's rows are then loaded.
  def retrieve_records
    ids = page_order_ids
    by_id = order_rows(Order.where(id: ids)).index_by(&:id)
    ids.filter_map { |id| by_id[id] }
  end

  # Rails 7.2 reads a table named in an order string as a reference to the
  # association of that name; an ordering node over raw SQL is not scanned
  # for references. Nodes are also how one sort covers several columns
  # (SORT_COLUMNS), so build every sort through sort_nodes rather than the
  # gem's string order.
  def sort_records(records)
    records.order(sort_nodes)
  end

  # One ordering node per sort column, in the sorted column's direction:
  # the column's own sort_query unless SORT_COLUMNS lists others. All
  # columns of one sort, and the tiebreak after them, share the sorted
  # column's direction.
  def sort_nodes
    applied_sorts.flat_map do |order|
      SORT_COLUMNS.fetch(order.column.column_name, [order.column.sort_query]).map do |sql|
        ordering(sql, order.direction)
      end
    end
  end

  # The requested sorts this draw applies: a sort on a column that does not
  # sort (seats) is dropped.
  def applied_sorts
    @applied_sorts ||= datatable.orders.select { |order| order.column&.orderable? }
  end

  def ordering(sql, direction)
    direction == 'DESC' ? Arel.sql(sql).desc : Arel.sql(sql).asc
  end

  def page_order_ids
    ids = narrow_scope.where(build_conditions)
    ids = sort_records(ids).order(tiebreaker) if datatable.orderable?
    ids = paginate_records(ids) if datatable.paginate?
    ids.pluck(:id)
  end

  # Joins only the to-one tables the active filters and sorts name: even an
  # inner addresses join turns a 70 ms Code sort into 350 ms. Every order has
  # an address (NOT NULL + foreign key), so that join can be inner; a
  # donation or pass order has no performance, so that one stays LEFT.
  def narrow_scope
    scope = count_scope
    scope = scope.joins(:address) if referenced_columns.include?(:name)
    scope = scope.left_outer_joins(:performance) if referenced_columns.include?(:code)
    scope
  end

  # The name filter (full_name/last_name) and sort need addresses; the code
  # filter and sort need performances. A global search tests every
  # searchable column.
  def referenced_columns
    @referenced_columns ||= begin
      searched = datatable.searchable? ? searchable_columns : search_columns
      sorted = datatable.orders.filter_map(&:column)
      (searched + sorted).map(&:column_name).uniq
    end
  end

  # Ends every page order on orders.id, in the primary sort's direction, so
  # the order is total by construction: rows neither repeat nor go missing
  # across LIMIT/OFFSET pages. A Name primary puts addresses.id before it, so
  # two patrons with the same name do not interleave.
  #
  # The cost, measured on dev (253,679 orders, query cache off): an
  # unfiltered Name sort was 0.3 ms a page as a pure walk of the
  # (last_name, first_name) index with addresses.id alone, and is ~135 ms
  # (page 1) to ~155 ms (200 pages in) with orders.id, because MySQL sorts a
  # temporary table of every order. Chosen deliberately so that paging never
  # repeats or drops a row.
  def tiebreaker
    primary = applied_sorts.first
    direction = primary&.direction || 'ASC'
    columns = primary&.column&.column_name == :name ? %w[addresses.id orders.id] : %w[orders.id]
    columns.map { |sql| ordering(sql, direction) }
  end

  # The gem counts by running count(:all) on get_raw_records, which turns
  # the eager-load joins into COUNT(DISTINCT) over every join, twice per
  # draw. Counting needs none of those joins.
  def records_total_count
    @records_total_count ||= count_scope.count
  end

  # No search term: same as the total, so skip the second query. Otherwise
  # join only the to-one tables the filters name (no row multiplication, so
  # no DISTINCT); see narrow_scope.
  def records_filtered_count
    return records_total_count if build_conditions.nil?

    @records_filtered_count ||= narrow_scope.where(build_conditions).count
  end

  def count_scope
    return Order.none unless current_user.present? && current_user.persisted?

    Order.allowed_for(current_user)
  end

  # Matches orders holding any seat whose location contains the term, as a
  # subquery so neither the rows nor the counts join seats. Same
  # case-insensitive substring match as the gem's default :like condition.
  def filter_by_seats
    lambda { |_column, value|
      term = "%#{Order.sanitize_sql_like(value.to_s)}%"
      seat_orders = SeatAssignment.joins(:seat).where(Seat.arel_table[:location].matches(term)).select(:order_uuid)
      Order.arel_table[:uuid].in(seat_orders.arel)
    }
  end

  def filter_by_status
    lambda { |column, value|
      if value == NEEDS_REVIEW
        orders = Order.arel_table
        orders[:review_flagged_at].not_eq(nil).and(orders[:reviewed_at].eq(nil))
      else
        column.table[column.field].matches("%#{value}%")
      end
    }
  end

  def filter_by_code
    lambda { |column, value|
      case value.downcase
      when 'pledge'
        ::Arel::Nodes::SqlLiteral.new('orders.type').eq('DonationPledgeOrder')
      when 'donation'
        ::Arel::Nodes::SqlLiteral.new('orders.type').matches('Donation%Order')
      when 'flexpass'
        ::Arel::Nodes::SqlLiteral.new('orders.type').eq('FlexPassOrder')
      when 'membership', 'member'
        ::Arel::Nodes::SqlLiteral.new('orders.type').eq('MembershipOrder')
      else
        ::Arel::Nodes::SqlLiteral.new('performances.performance_code').matches("%#{column.search.value.upcase}%")
      end
    }
  end

  def current_user
    @current_user ||= options[:current_user]
  end

  def filter_column_condition
    ->(column, _value) { column.table[column.field].eq(column.search.value) }
  end
end
