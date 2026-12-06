# DataTables reads each row's id from DT_RowId (exact case); a row keyed
# DT_RowID gets no DOM id, and the Select extension then cannot keep it
# selected across server-side redraws. Expects `rows` (the JSON `data` array)
# and `record_id`.
RSpec.shared_examples 'a datatable whose rows carry DT_RowId' do
  it 'identifies each row by DT_RowId equal to the record id, never DT_RowID' do
    expect(rows).not_to be_empty
    expect(rows.pluck('DT_RowId').map(&:to_s)).to include(record_id.to_s)
    expect(rows.flat_map(&:keys)).not_to include('DT_RowID')
  end
end

# A DataTables request naming +column_names+, as the admin pages send it.
module DatatableRowIdParams
  def datatable_row_id_params(column_names, extra = {})
    columns = column_names.each_with_index.to_h do |name, index|
      [index.to_s, { data: name, name: '', searchable: 'false', orderable: 'false',
                     search: { value: '', regex: 'false' } }]
    end
    { draw: '1', start: '0', length: '25', columns: columns,
      search: { value: '', regex: 'false' } }.merge(extra)
  end
end
