require 'rails_helper'

RSpec.describe 'a performance' do
  before(:each) do
    @production = FactoryBot.create(:production, capacity: 10)
    @performance = FactoryBot.create(:performance, production: @production)
  end

  it 'returns an allocation given a ticket class code' do
    allocation = @performance.ticket_class_allocations.last
    expect(@performance.allocation(allocation.ticket_class.class_code)).to eq(allocation)
  end

  it 'populates ticket class allocations on demand' do
    ticket_class = FactoryBot.create(:ticket_class, class_code: 'TESTA', production: @production,
                                                    ticket_price: 10, web_visible: true)
    ticket_class2 = FactoryBot.create(:ticket_class, class_code: 'TESTB', production: @production,
                                                     ticket_price: 20, web_visible: true)
    @production.reload
    @performance.reload
    @performance.populate_ticket_class_allocations
    expect(@performance.ticket_class_allocations.map { |tca| tca.ticket_class }).to include(ticket_class)
    expect(@performance.ticket_class_allocations.map { |tca| tca.ticket_class }).to include(ticket_class2)
  end

  it 'cascades availability based on triggered sales targets' do
    ticket_class = FactoryBot.create(:ticket_class, class_code: 'TESTA', production: @production,
                                                    ticket_price: 10, web_visible: true)
    ticket_class2 = FactoryBot.create(:ticket_class, class_code: 'TESTB', production: @production,
                                                     ticket_price: 20, web_visible: true)
    ticket_class3 = FactoryBot.create(:ticket_class, class_code: 'TESTC', production: @production,
                                                     ticket_price: 1, web_visible: true)
    @production.reload
    @performance.production.reload
    @performance.populate_ticket_class_allocations
    allocation = @performance.allocation(ticket_class.class_code)
    allocation.available = true
    allocation.shiftable = true
    allocation.shift_to_code = ticket_class2.class_code
    allocation.shift_days_before_performance = 1000
    allocation.save
    allocation2 = @performance.allocation(ticket_class2.class_code)
    allocation2.available = false
    allocation2.shiftable = true
    allocation2.shift_to_code = ticket_class3.class_code
    allocation2.shift_days_before_performance = 1000
    allocation2.save
    allocation3 = @performance.allocation(ticket_class3.class_code)
    allocation3.available = false
    allocation3.save
    expect(@performance.allocation(ticket_class3.class_code).available?).to be false
    @performance.scan_ticket_allocation_triggers
    @performance.ticket_class_allocations.reload
    expect(@performance.allocation(ticket_class.class_code).available?).to be false
    expect(@performance.allocation(ticket_class2.class_code).available?).to be false
    expect(@performance.allocation(ticket_class3.class_code).available?).to be true
  end

  it 'skips a shift whose target has no allocation on this performance instead of aborting the scan' do
    orphaned = FactoryBot.create(:ticket_class, class_code: 'TESTX', production: @production, ticket_price: 10,
                                                auto_attach: false)
    ticket_class = FactoryBot.create(:ticket_class, class_code: 'TESTA', production: @production, ticket_price: 10,
                                                    auto_attach: false)
    ticket_class2 = FactoryBot.create(:ticket_class, class_code: 'TESTB', production: @production, ticket_price: 20,
                                                     auto_attach: false)
    @production.reload
    @performance.save! # populate rows
    @performance.allocation(orphaned.class_code).update!(available: true, shiftable: true,
                                                         shift_to_code: 'NOSUCHCODE',
                                                         shift_days_before_performance: 1000)
    @performance.allocation(ticket_class.class_code).update!(available: true, shiftable: true,
                                                             shift_to_code: ticket_class2.class_code,
                                                             shift_days_before_performance: 1000)

    expect { @performance.scan_ticket_allocation_triggers }.not_to raise_error

    @performance.ticket_class_allocations.reload
    expect(@performance.allocation(orphaned.class_code).available?).to be true
    expect(@performance.allocation(ticket_class.class_code).available?).to be false
    expect(@performance.allocation(ticket_class2.class_code).available?).to be true
  end

  describe '#sold_out?' do
    def sell_seats(performance, count)
      count.times do
        FactoryBot.create(:ticket_order, :for_a_single_ticket, :paid_with_credit_card, performance: performance)
      end
    end

    def create_addon_allocation(production, performance)
      # Mirrors the "Closed-Captioning Tablet" class that masked ADOL0830's
      # sold-out status: web-visible add-on that does not occupy a seat.
      addon = FactoryBot.create(:ticket_class, class_code: 'CCTABLET', class_name: 'Closed-Captioning Tablet',
                                               production: production, ticket_price: 0,
                                               web_visible: true, holds_seats: false)
      FactoryBot.create(:ticket_class_allocation, performance: performance, ticket_class: addon, available: true)
    end

    it 'is sold out at zero seats even when a web-visible non-seat-holding add-on remains available' do
      production = FactoryBot.create(:production, capacity: 2)
      performance = FactoryBot.create(:general_admission, production: production, performance_date: Date.current)
      sell_seats(performance, 2)
      create_addon_allocation(production, performance)

      expect(performance.reload.sold_out?).to be true
    end

    it 'is sold out when every seat is taken and only seat-holding classes exist' do
      production = FactoryBot.create(:production, capacity: 2)
      performance = FactoryBot.create(:general_admission, production: production, performance_date: Date.current)
      sell_seats(performance, 2)

      expect(performance.reload.sold_out?).to be true
    end

    it 'is not sold out while seats remain' do
      production = FactoryBot.create(:production, capacity: 3)
      performance = FactoryBot.create(:general_admission, production: production, performance_date: Date.current)
      sell_seats(performance, 2)
      create_addon_allocation(production, performance)

      expect(performance.reload.sold_out?).to be false
    end
  end

  describe 'pasted special feature copy' do
    # Verbatim from the crash report: box office pasted this into the admin form
    # and the latin1 column rejected the byte-order marks with
    # Mysql2::Error: Incorrect string value: '\xEF\xBB\xBFBla...'
    let(:pasted_markdown) do
      "﻿[1] Blackout Night: This performance is specifically dedicated to serving " \
        "and celebrating ﻿Black-identifying theatergoers and the Black community at large."
    end

    it 'saves copy containing byte-order marks' do
      expect { @performance.update!(special_feature_display_markdown: pasted_markdown) }.not_to raise_error

      expect(@performance.reload.special_feature_display_markdown)
        .to eq('[1] Blackout Night: This performance is specifically dedicated to serving ' \
               'and celebrating Black-identifying theatergoers and the Black community at large.')
    end

    it 'stores emoji and non-Latin scripts now that the column is utf8mb4' do
      @performance.update!(special_feature_email_markdown: "Opening night \u{1F389} 你好")

      expect(@performance.reload.special_feature_email_markdown).to eq("Opening night \u{1F389} 你好")
    end

    it 'stores legitimate typography unchanged' do
      typography = "Featuring “Hamlet” — a café favorite… naïve, £2.50"

      @performance.update!(special_feature_display_markdown: typography)

      expect(@performance.reload.special_feature_display_markdown).to eq(typography)
    end
  end

  # Calendar footnotes are gathered by key. Custom special-feature copy is keyed
  # by its own text so that performances repeating the same note share one
  # footnote instead of printing it once per performance.
  describe '#custom_footnote_key' do
    def performance_with(markdown)
      Performance.new(special_feature_display_markdown: markdown)
    end

    it 'is nil when no custom special feature is set' do
      expect(performance_with(nil).custom_footnote_key).to be_nil
      expect(performance_with('  ').custom_footnote_key).to be_nil
    end

    it 'matches for two performances sharing identical copy' do
      note = 'Post-show discussion with the cast'

      expect(performance_with(note).custom_footnote_key)
        .to eq(performance_with(note).custom_footnote_key)
    end

    it 'ignores surrounding whitespace when matching' do
      expect(performance_with("Open captioned\n").custom_footnote_key)
        .to eq(performance_with('Open captioned').custom_footnote_key)
    end

    it 'differs for different copy' do
      expect(performance_with('Open captioned').custom_footnote_key)
        .not_to eq(performance_with('ASL interpreted').custom_footnote_key)
    end

    it 'round-trips the copy through the key' do
      key = performance_with('Talkback follows').custom_footnote_key

      expect(Performance.custom_footnote?(key)).to be true
      expect(Performance.custom_footnote_text(key)).to eq('Talkback follows')
    end

    it 'does not claim a SpecialFeature short_name as a custom footnote' do
      expect(Performance.custom_footnote?('ASL')).to be false
    end
  end
end

RSpec.describe Performance, '#active_special_features' do
  it 'returns only the attached features that are Active' do
    performance = FactoryBot.create(:performance)
    active = SpecialFeature.create!(short_name: 'Talkback', status: SpecialFeature::ACTIVE, description: 'Talkback')
    retired = SpecialFeature.create!(short_name: 'Retired', status: SpecialFeature::INACTIVE, description: 'Retired')
    performance.special_features << [active, retired]

    expect(performance.reload.active_special_features).to eq([active])
    expect(performance.special_features).to include(retired) # still attached
  end
end

RSpec.describe Performance, '#destroy' do
  it 'is refused while the performance has ticket orders' do
    order = FactoryBot.create(:ticket_order, :for_a_pair_of_tickets, :paid_with_cash)
    performance = order.performance

    expect(performance.destroy).to be false
    expect(Performance.exists?(performance.id)).to be true
    expect(TicketClassAllocation.where(performance_id: performance.id)).to exist
  end

  it 'destroys its ticket class allocations when nothing has sold' do
    production = FactoryBot.create(:production)
    performance = FactoryBot.create(:performance, production: production)
    ticket_class = FactoryBot.create(:ticket_class, production: production, class_code: 'PDEL')
    performance.ticket_class_allocations.find_or_create_by!(ticket_class: ticket_class)

    expect(performance.destroy).to be_truthy
    expect(Performance.exists?(performance.id)).to be false
    expect(TicketClassAllocation.where(performance_id: performance.id)).to be_empty
    expect(TicketClass.exists?(ticket_class.id)).to be true
  end
end

RSpec.describe Performance, 'activated_at' do
  let(:production) { FactoryBot.create(:production) }

  it 'is stamped when a performance is created Active' do
    freeze_time do
      performance = FactoryBot.create(:performance, production: production, status: Performance::ACTIVE)

      expect(performance.reload.activated_at).to eq(Time.current)
    end
  end

  it 'stays nil when a performance is created Inactive' do
    performance = FactoryBot.create(:performance, production: production, status: Performance::INACTIVE)

    expect(performance.reload.activated_at).to be_nil
  end

  it 'is stamped when an Inactive performance becomes Active' do
    performance = FactoryBot.create(:performance, production: production, status: Performance::INACTIVE)

    freeze_time do
      performance.update!(status: Performance::ACTIVE)

      expect(performance.reload.activated_at).to eq(Time.current)
    end
  end

  it 'keeps the first activation when the performance is deactivated and reactivated' do
    first_activation = 3.days.ago.change(usec: 0)
    performance = travel_to(first_activation) do
      FactoryBot.create(:performance, production: production, status: Performance::ACTIVE)
    end

    performance.update!(status: Performance::INACTIVE)
    expect(performance.reload.activated_at).to eq(first_activation)

    performance.update!(status: Performance::ACTIVE)
    expect(performance.reload.activated_at).to eq(first_activation)
  end

  it 'is stamped afresh for a duplicated performance' do
    source = FactoryBot.create(:performance, production: production, status: Performance::ACTIVE)
    source.update_column(:activated_at, 30.days.ago)

    copy = source.dup
    copy.performance_code = "#{production.production_code}DUP"
    copy.performance_date = source.performance_date + 1.day
    copy.performance_time = source.performance_time + 1.hour
    copy.save!

    expect(copy.reload.activated_at).to be_within(1.minute).of(Time.current)
    expect(source.reload.activated_at).to be_within(1.minute).of(30.days.ago)
  end
end

RSpec.describe Performance, '#box_office_digital_default?' do
  # Noon a few days out: every curtain below falls on the same date, well
  # clear of midnight, and on a quarter hour so the factory keeps it as given.
  let(:show_date) { Date.current + 3.days }
  let(:now) { Time.zone.local(show_date.year, show_date.month, show_date.day, 12) }
  let(:location) { FactoryBot.create(:location) }
  let(:digital_venue) { FactoryBot.create(:venue, location: location) }
  let(:plain_venue) { FactoryBot.create(:venue, location: FactoryBot.create(:location)) }

  around { |example| travel_to(now) { example.run } }

  before do
    FactoryBot.create(:visit_block, :digital_ticket, location: location, venues: [digital_venue])
  end

  def performance_at(hour, min = 0, venue: digital_venue)
    production = FactoryBot.create(:production, venue: venue)
    performance = FactoryBot.create(:performance, production: production, performance_date: show_date,
                                                  performance_time: Time.zone.local(show_date.year, show_date.month,
                                                                                    show_date.day, hour, min))
    expect(performance.performance_at).to eq(Time.zone.local(show_date.year, show_date.month, show_date.day, hour, min))
    performance
  end

  it 'is true when the curtain is more than two hours away at a digital venue' do
    expect(performance_at(14, 15).box_office_digital_default?).to be true
  end

  it 'is false when the curtain is exactly two hours away' do
    expect(Performance::BOX_OFFICE_DIGITAL_LEAD_TIME).to eq(2.hours)
    expect(performance_at(14).box_office_digital_default?).to be false
  end

  it 'is false when the curtain is less than two hours away' do
    expect(performance_at(13, 45).box_office_digital_default?).to be false
  end

  it 'is false once the performance has started' do
    expect(performance_at(11).box_office_digital_default?).to be false
  end

  it 'is false at a venue without a digital ticket block, however far off' do
    expect(performance_at(19, venue: plain_venue).box_office_digital_default?).to be false
  end
end
