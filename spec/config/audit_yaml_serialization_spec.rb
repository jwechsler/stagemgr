require 'rails_helper'

# Guards config.active_record.yaml_column_permitted_classes in
# config/application.rb. Rails 7.1 dumps YAML columns with YAML.safe_dump, which
# raises Psych::DisallowedClass for any class not on that list, so the audited
# gem's audited_changes column cannot save a change whose value type is missing.
# Order (and its subclasses) is the only audited model; it has no decimal
# column, so BigDecimal is covered with an audit written directly.
RSpec.describe 'audit YAML serialization' do
  let(:order) { FactoryBot.create(:ticket_order) }

  def update_and_reload_changes(attributes)
    order.update!(attributes)
    audit = order.audits.reorder(:version).last
    expect(audit.audited_changes.keys).to include(*attributes.keys.map(&:to_s))
    audit.reload.audited_changes
  end

  it 'saves and reloads a Date change' do
    gift_date = Date.current + 3
    changes = update_and_reload_changes(gift_date: gift_date)

    expect(changes['gift_date']).to eq([nil, gift_date])
    expect(changes['gift_date'].last).to be_a(Date)
  end

  it 'saves and reloads a datetime change as ActiveSupport::TimeWithZone' do
    synced_at = Time.current.change(usec: 0)
    changes = update_and_reload_changes(sf_last_sync_at: synced_at)

    expect(changes['sf_last_sync_at'].last).to be_a(ActiveSupport::TimeWithZone)
    expect(changes['sf_last_sync_at'].last).to eq(synced_at)
  end

  it 'saves and reloads a datetime change between two times' do
    first = 2.days.ago.change(usec: 0)
    second = 1.day.ago.change(usec: 0)
    order.update!(review_flagged_at: first)
    changes = update_and_reload_changes(review_flagged_at: second)

    expect(changes['review_flagged_at']).to eq([first, second])
  end

  it 'saves and reloads a boolean change' do
    changes = update_and_reload_changes(suppress_receipt: true)

    expect(changes['suppress_receipt']).to eq([false, true])
  end

  it 'saves and reloads an integer change' do
    changes = update_and_reload_changes(print_order_id: 42)

    expect(changes['print_order_id']).to eq([nil, 42])
  end

  it 'saves and reloads a string change' do
    order.update!(campaign: 'Online')
    changes = update_and_reload_changes(campaign: 'Box Office')

    expect(changes['campaign']).to eq(['Online', 'Box Office'])
  end

  it 'saves and reloads a nil to value change' do
    expect(order.special_request).to be_nil
    changes = update_and_reload_changes(special_request: 'Aisle seat')

    expect(changes['special_request']).to eq([nil, 'Aisle seat'])
  end

  it 'saves and reloads the create audit of a new order' do
    audit = order.audits.find_by!(action: 'create')

    expect(audit.reload.audited_changes['uuid']).to eq(order.uuid)
  end

  it 'saves and reloads a BigDecimal value' do
    audit = order.audits.create!(action: 'update',
                                 audited_changes: { 'amount' => [BigDecimal('10.50'), BigDecimal('12.25')] })

    expect(audit.reload.audited_changes['amount']).to eq([BigDecimal('10.50'), BigDecimal('12.25')])
    expect(audit.audited_changes['amount']).to all(be_a(BigDecimal))
  end

  it 'saves and reloads a DateTime value' do
    stamp = DateTime.new(2026, 11, 30, 19, 30, 0)
    audit = order.audits.create!(action: 'update', audited_changes: { 'stamp' => [nil, stamp] })

    expect(audit.reload.audited_changes['stamp']).to eq([nil, stamp])
  end
end
