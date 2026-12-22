require 'rails_helper'
require Rails.root.join('spec/support/hostile_text')

# The table every on-screen generic report shares.
RSpec.describe 'admin/reports/_generic', type: :view do
  include HostileText

  let(:patron_columns) { %i[patron_name special_request notes hold_under marketing_source] }

  def render_table(headers, rows)
    render partial: 'admin/reports/generic', locals: { headers: headers, report_body: rows }
    rendered
  end

  it 'prints hostile text in every patron-typed column as text' do
    row = patron_columns.index_with(HostileText::HOSTILE)

    expect_inert(render_table(patron_columns, [row]), times: patron_columns.size)
  end

  it 'prints ordinary punctuation as typed, escaped once' do
    row = patron_columns.index_with(HostileText::ORDINARY)

    expect_escaped_once(render_table(patron_columns, [row]), times: patron_columns.size)
  end

  it 'prints a hostile patron name and email from the flex pass patron report as text' do
    order = FactoryBot.create(:flex_pass_order)
    order.address.update_columns(full_name: HostileText::HOSTILE, email: HostileText::HOSTILE)
    report = FlexPassPatronReport.new(Date.current - 7, Date.current)
    allow(report).to receive(:save_report_to_filestore)

    expect_inert(render_table(*report.create), times: 2)
  end

  it 'still renders links built with safe helpers, money and check marks' do
    row = { order: view.link_to(HostileText::ORDINARY, '/admin/orders/1'), total: Money.new(1250), member: true }

    doc = Nokogiri::HTML.fragment(render_table(row.keys, [row]))

    expect(doc.at_css('td a[href="/admin/orders/1"]').text).to eq(HostileText::ORDINARY)
    expect(doc.at_css('td.currency').text).to include('12.50')
    expect(doc.at_css('td.boolean').text.strip).to eq("\u2717")
  end
end
