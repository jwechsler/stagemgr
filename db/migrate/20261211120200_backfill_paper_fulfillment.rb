class BackfillPaperFulfillment < ActiveRecord::Migration[7.2]
  # Every ticket order fulfilled before digital tickets existed was printed,
  # so stamp fulfilled_via = 'paper' on the Fulfilled orders that hold an
  # in-person ticket and have no channel yet. fulfilled_at is NOT set: the
  # time was never recorded. Plain SQL in id-range batches, so no statement
  # locks ~200k rows at once; no models or callbacks, updated_at untouched.
  disable_ddl_transaction!

  BATCH_SIZE = 10_000

  def up
    min_id, max_id = select_rows('SELECT MIN(id), MAX(id) FROM orders').first
    return if min_id.nil?

    (min_id.to_i..max_id.to_i).step(BATCH_SIZE) do |start_id|
      execute(batch_sql(start_id, start_id + BATCH_SIZE - 1))
    end
  end

  # The stamp cannot be told apart from later paper stamps, so there is
  # nothing safe to undo.
  def down; end

  private

  def batch_sql(first_id, last_id)
    <<~SQL.squish
      UPDATE orders SET fulfilled_via = 'paper'
      WHERE id BETWEEN #{first_id.to_i} AND #{last_id.to_i}
        AND type = 'TicketOrder' AND status = 'Fulfilled' AND fulfilled_via IS NULL
        AND EXISTS (SELECT 1 FROM line_items li
                    JOIN ticket_classes tc ON tc.id = li.ticket_class_id
                    WHERE li.order_id = orders.id AND tc.admission = 'in_person')
    SQL
  end
end
