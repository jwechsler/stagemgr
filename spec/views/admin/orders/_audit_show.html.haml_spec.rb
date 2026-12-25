require 'rails_helper'
require Rails.root.join('spec/support/hostile_text')

# The change history on every admin order page.
RSpec.describe 'admin/orders/_audit_show', type: :view do
  include HostileText

  let(:fields) { %w[special_request notes hold_under marketing_source] }
  let(:order) { FactoryBot.create(:ticket_order) }
  let(:may_view_passes) { true }

  before { allow(view).to receive(:can?).with(:view_passes, FlexPassOffer).and_return(may_view_passes) }

  # One revision of the given kind, holding what the patron typed.
  def render_history(action, changes)
    order.audits.destroy_all
    order.audits.create!(action: action, audited_changes: changes)
    render partial: 'admin/orders/audit_show', locals: { order_form: order.reload }
    rendered
  end

  it 'prints hostile values on a new order as text' do
    html = render_history('create', fields.index_with(HostileText::HOSTILE))

    expect_inert(html, times: fields.size)
    expect(html).to include('special_request is ')
  end

  it 'prints hostile old and new values on a changed order as text' do
    html = render_history('update', fields.index_with([HostileText::SCRIPT, HostileText::IMAGE]))

    expect_inert(html, typed: HostileText::SCRIPT, times: fields.size)
    expect_inert(html, typed: HostileText::IMAGE, times: fields.size)
    expect(html).to include('hold_under changed to ')
  end

  it 'prints ordinary punctuation escaped once, one field per line' do
    html = render_history('create', fields.index_with(HostileText::ORDINARY))

    expect_escaped_once(html, times: fields.size)
    # One break per field and the one that ends the history.
    expect(Nokogiri::HTML.fragment(html).css('br').size).to eq(fields.size + 1)
  end

  it 'prints text recorded by a real order update as text' do
    order.update!(notes: HostileText::HOSTILE)
    expect(order.audits.reload.last.audited_changes).to have_key('notes')

    render partial: 'admin/orders/audit_show', locals: { order_form: order.reload }

    expect_inert(rendered)
  end

  context 'for a user who may not view passes' do
    let(:may_view_passes) { false }

    it 'leaves a pass code out of the history and prints the other fields' do
      html = render_history('update', 'flex_pass_code' => [nil, 'PASSCODE99'], 'notes' => [nil, 'left at will call'])

      expect(html).to include('notes changed to ')
      expect(html).not_to include('PASSCODE99', 'flex_pass_code')
    end
  end

  it 'prints a pass code in the history for a user who may view passes' do
    html = render_history('update', 'flex_pass_code' => [nil, 'PASSCODE99'])

    expect(html).to include('PASSCODE99')
  end
end
