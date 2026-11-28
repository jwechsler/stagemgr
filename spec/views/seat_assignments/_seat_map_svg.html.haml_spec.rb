require 'rails_helper'

# The live seat map shared by the public order page, admin Change Seating and
# admin order entry. The seat scripts bind to `#seatingmap circle` and read
# its classes and data attributes; the stylesheet shows the cross and hides
# the icon with sibling selectors from the circle, so the element order inside
# each seat link is part of the contract too.
RSpec.describe 'seat_assignments/_seat_map_svg', type: :view do
  let(:order_uuid) { SecureRandom.uuid }
  let(:venue) { FactoryBot.create(:venue) }
  let(:seat_map) { FactoryBot.create(:seat_map, venue: venue, seat_count: 0) }

  before do
    # Attached with a recorded size, as the Cucumber "is plotted" steps do:
    # SeatMap#save_image_dimensions would otherwise measure the PNG.
    blob = ActiveStorage::Blob.create_and_upload!(
      io: StringIO.new(Vips::Image.black(1, 1).write_to_buffer('.png')), filename: 'seat-map.png',
      content_type: 'image/png', metadata: { identified: true, analyzed: true, width: 400, height: 100 }
    )
    ActiveStorage::Attachment.create!(name: 'base_image_map', record: seat_map, blob: blob)
  end

  def add_seat(location, zone: 'A', feature: nil, block_code: nil, origin_x: 20)
    FactoryBot.create(:seat, seat_map: seat_map, location: location, zone: zone, feature: feature,
                             block_code: block_code, origin_x: origin_x, origin_y: 50, width: 10, height: 10)
  end

  def performance
    @performance ||= begin
      production = FactoryBot.create(:production, venue: venue, seat_map: seat_map)
      FactoryBot.create(:performance, production: production).tap do |perf|
        SeatAssignment.available_seat_assignments(perf)
      end
    end
  end

  def assignment_for(seat)
    performance.seat_assignments.find_by!(seat: seat)
  end

  def render_map(**extra_locals)
    performance.reload # drop the assignments cached before a state change, as a fresh request would
    render partial: 'seat_assignments/seat_map_svg',
           locals: { performance: performance, order_uuid: order_uuid }.merge(extra_locals)
    Nokogiri::HTML.fragment(rendered)
  end

  def circle_for(doc, seat)
    doc.at_css("#seatingmap circle.seat[data-location='#{seat.location}']")
  end

  def legend_labels(doc)
    doc.css('figcaption.seat-legend .seat-legend__label').map(&:text)
  end

  def legend_item(doc, label)
    doc.css('figcaption.seat-legend li.seat-legend__item')
       .find { |item| item.at_css('.seat-legend__label')&.text == label }
  end

  context 'with plain, wheelchair, removable and overflow seats' do
    let!(:plain) { add_seat('A1', origin_x: 20) }
    let!(:wheelchair) { add_seat('A2', feature: 'wheelchair', block_code: 'W1', origin_x: 50) }
    let!(:removable) { add_seat('A3', feature: 'removable', block_code: 'W1', origin_x: 80) }
    let!(:overflow) { add_seat('A4', feature: 'overflow', block_code: 'W1', origin_x: 110) }
    let(:seats) { [plain, wheelchair, removable, overflow] }

    it 'draws one seat circle per seat inside a link, with its data attributes' do
      doc = render_map

      expect(doc.css('#seatingmap circle.seat').size).to eq(seats.size)
      seats.each do |seat|
        circle = circle_for(doc, seat)
        expect(circle).not_to be_nil, "no circle for #{seat.location}"
        expect(circle.parent.name).to eq('a')
        expect(circle.parent['xlink:href']).to eq("#?id=#{seat.location}")
        expect(circle['data-assignment-id']).to eq(assignment_for(seat).id.to_s)
        expect(circle['data-status']).to eq('available')
        expect(circle['data-zone']).to eq('A')
        expect(circle['data-accessible']).to eq(seat.accessible?.to_s)
        expect([circle['cx'], circle['cy'], circle['r']]).to eq([seat.origin_x.to_s, '50', '10'])
      end
    end

    it 'follows every circle with a taken cross' do
      doc = render_map

      seats.each do |seat|
        link = circle_for(doc, seat).parent
        expect(link.css('path.seat-x').size).to eq(1)
      end
    end

    it 'gives wheelchair, removable and overflow seats the icon, and plain seats none' do
      doc = render_map

      expect(circle_for(doc, wheelchair).parent.css('use.seat-icon').size).to eq(1)
      expect(circle_for(doc, removable).parent.css('use.seat-icon').size).to eq(1)
      expect(circle_for(doc, overflow).parent.css('use.seat-icon').size).to eq(1)
      expect(circle_for(doc, plain).parent.css('use.seat-icon')).to be_empty
    end

    it 'draws the icon on an overflow seat and makes it accessible' do
      circle = circle_for(render_map, overflow)

      expect(circle['data-accessible']).to eq('true')
      expect(circle.parent.css('use.seat-icon').size).to eq(1)
    end

    it 'puts the circle first, then the cross, then the icon (the CSS sibling selectors need it)' do
      doc = render_map

      expect(circle_for(doc, wheelchair).parent.element_children.pluck('class'))
        .to eq(['seat available', 'seat-x', 'seat-icon'])
      expect(circle_for(doc, plain).parent.element_children.pluck('class'))
        .to eq(['seat available', 'seat-x'])
    end

    it 'defines the wheelchair symbol once, in the defs' do
      doc = render_map

      expect(doc.css('#seatingmap svg > defs > symbol#seat-icon-wheelchair').size).to eq(1)
    end

    it 'lists the accessible key in the legend' do
      expect(legend_labels(render_map)).to eq(['Available', 'Your seats', 'Taken', 'Wheelchair accessible'])
    end

    it 'keeps circles out of the legend, so the only circles in the figure are seats' do
      doc = render_map

      expect(doc.css('#seatingmap circle').size).to eq(seats.size)
      expect(doc.css('figcaption.seat-legend circle')).to be_empty
      # Available, Your seats and Taken; the wheelchair entry is the icon alone.
      expect(doc.css('figcaption.seat-legend ellipse').size).to eq(3)
    end
  end

  context 'with seats in each state' do
    let!(:open_seat) { add_seat('B1', origin_x: 20) }
    let!(:taken_seat) { add_seat('B2', origin_x: 50) }
    let!(:own_seat) { add_seat('B3', origin_x: 80) }

    before do
      assignment_for(taken_seat).update!(status: SeatAssignment::ASSIGNED, order_uuid: SecureRandom.uuid)
      assignment_for(own_seat).update!(status: SeatAssignment::TEMPORARY, order_uuid: order_uuid)
    end

    it 'marks open, taken and this order\'s seats available, unavailable and assigned' do
      doc = render_map

      { open_seat => 'available', taken_seat => 'unavailable', own_seat => 'assigned' }.each do |seat, state|
        circle = circle_for(doc, seat)
        expect(circle['class']).to eq("seat #{state}")
        expect(circle['data-status']).to eq(state)
      end
    end
  end

  context 'with no tagged seat' do
    before do
      add_seat('C1', origin_x: 20)
      add_seat('C2', origin_x: 50)
    end

    it 'leaves out the wheelchair symbol, icons and legend entry' do
      doc = render_map

      expect(doc.css('symbol#seat-icon-wheelchair')).to be_empty
      expect(doc.css('defs')).to be_empty
      expect(doc.css('use.seat-icon')).to be_empty
      expect(legend_labels(doc)).to eq(['Available', 'Your seats', 'Taken'])
    end
  end

  context 'when the only tagged seat is overflow' do
    before do
      add_seat('C1', origin_x: 20)
      add_seat('C2', feature: 'overflow', block_code: 'X1', origin_x: 50)
    end

    it 'still defines the symbol, draws the icon and lists the wheelchair legend entry' do
      doc = render_map

      expect(doc.css('symbol#seat-icon-wheelchair').size).to eq(1)
      expect(doc.css('#seatingmap a use.seat-icon').size).to eq(1)
      expect(legend_labels(doc)).to eq(['Available', 'Your seats', 'Taken', 'Wheelchair accessible'])
    end
  end

  context 'on an unzoned map' do
    before do
      add_seat('D1', zone: 'B', origin_x: 20)
      add_seat('D2', zone: 'A', origin_x: 50)
    end

    it 'gives the circles neither seat--zoned nor a style' do
      doc = render_map

      doc.css('#seatingmap circle.seat').each do |circle|
        expect(circle['class']).not_to include('seat--zoned')
        # HAML 6 writes a nil style as style="" (the pre-phase-3 partials did
        # too); what matters is that no zone colour is set.
        expect(circle['style'].to_s).to be_empty
      end
      expect(doc.css('figcaption.seat-legend ellipse').pluck('style').compact).to be_empty
    end
  end

  context 'on a zoned map with two zones' do
    let!(:zone_b_seat) { add_seat('E1', zone: 'B', origin_x: 20) }
    let!(:zone_a_seat) { add_seat('E2', zone: 'A', feature: 'wheelchair', block_code: 'W1', origin_x: 50) }

    before { seat_map.update!(present_as_zoned: true) }

    it 'fills each zone with its palette colour in sorted-zone order' do
      doc = render_map

      [[zone_a_seat, 0], [zone_b_seat, 1]].each do |seat, index|
        circle = circle_for(doc, seat)
        expect(circle['class']).to eq('seat available seat--zoned')
        expect(circle['style']).to eq("--zone-fill:#{ZoneHelper::ZONE_PALETTE[index]}")
      end
    end

    it 'lists one legend entry per zone instead of Available' do
      doc = render_map

      expect(legend_labels(doc)).to eq(['Zone A', 'Zone B', 'Your seats', 'Taken', 'Wheelchair accessible'])
      zone_swatches = doc.css('figcaption.seat-legend ellipse.seat--zoned').pluck('style')
      expect(zone_swatches.first(2)).to eq(ZoneHelper::ZONE_PALETTE.first(2).map { |c| "--zone-fill:#{c}" })
    end
  end
  # Staff-only markers. A patron must learn nothing about other patrons, nor
  # which seats are removable or overflow, so the public render carries none.
  context 'with a removable seat, a held overflow seat and another order\'s wheelchair in use' do
    let!(:plain) { add_seat('F1', origin_x: 20) }
    let!(:in_use) { add_seat('F2', feature: 'wheelchair', block_code: 'QX7', origin_x: 50) }
    let!(:removable) { add_seat('F3', feature: 'removable', block_code: 'QX7', origin_x: 80) }
    let!(:overflow) { add_seat('F4', feature: 'overflow', block_code: 'QX7', origin_x: 110) }
    let!(:own_wheelchair) { add_seat('F5', feature: 'wheelchair', block_code: 'ZK9', origin_x: 140) }
    let!(:transfer) { add_seat('F6', feature: 'removable', block_code: 'ZK9', origin_x: 170) }
    let!(:own_transfer) { add_seat('F7', feature: 'wheelchair', block_code: 'ZK9', origin_x: 200) }
    let(:staff_only) do
      ['seat--removable', 'seat--overflow', 'seat--wheelchair-in-use', '<title', 'Removable', 'Overflow',
       'Wheelchair in use', 'QX7', 'ZK9', 'held for a wheelchair', 'wheelchair in use', 'seat--wheelchair-transfer',
       'transfers']
    end

    before do
      assignment_for(in_use).update!(status: SeatAssignment::ASSIGNED, order_uuid: SecureRandom.uuid,
                                     accessibility: SeatAssignment::WHEELCHAIR)
      assignment_for(own_wheelchair).update!(status: SeatAssignment::ASSIGNED, order_uuid: order_uuid,
                                             accessibility: SeatAssignment::WHEELCHAIR)
      assignment_for(transfer).update!(status: SeatAssignment::ASSIGNED, order_uuid: SecureRandom.uuid,
                                       accessibility: SeatAssignment::TRANSFER)
      assignment_for(own_transfer).update!(status: SeatAssignment::ASSIGNED, order_uuid: order_uuid,
                                           accessibility: SeatAssignment::TRANSFER)
      assignment_for(overflow).update!(status: SeatAssignment::BROKEN)
    end

    it 'leaks none of the staff markers into the public render (staff_view omitted)' do
      render_map
      html = rendered.to_s

      staff_only.each { |text| expect(html).not_to include(text), "public map leaks #{text.inspect}" }
    end

    it 'leaks none of them with staff_view: false either' do
      render_map(staff_view: false)
      html = rendered.to_s

      staff_only.each { |text| expect(html).not_to include(text), "public map leaks #{text.inspect}" }
    end

    it 'adds the feature modifiers on the staff view and shows other orders\' wheelchair seats as plain taken' do
      doc = render_map(staff_view: true)

      expect(circle_for(doc, removable)['class']).to eq('seat available seat--removable')
      expect(circle_for(doc, overflow)['class']).to eq('seat unavailable seat--overflow')
      expect(circle_for(doc, in_use)['class']).to eq('seat unavailable')
      expect(circle_for(doc, own_wheelchair)['class']).to eq('seat assigned')
      expect(circle_for(doc, transfer)['class']).to eq('seat unavailable seat--removable')
      expect(circle_for(doc, own_transfer)['class']).to eq('seat assigned')
      expect(circle_for(doc, plain)['class']).to eq('seat available')
    end

    it 'puts a title inside the circle of each featured seat and none on a plain seat' do
      doc = render_map(staff_view: true)

      expect(circle_for(doc, overflow).at_css('title').text)
        .to eq('F4 · overflow · block QX7 · held for a wheelchair in this block')
      expect(circle_for(doc, removable).at_css('title').text).to eq('F3 · removable · block QX7')
      expect(circle_for(doc, in_use).at_css('title').text).to eq('F2 · wheelchair · block QX7 · wheelchair in use')
      expect(circle_for(doc, transfer).at_css('title').text)
        .to eq('F6 · removable · block ZK9 · wheelchair user, transfers to seat')
      expect(circle_for(doc, plain).at_css('title')).to be_nil
      expect(doc.css('#seatingmap title').map { |t| t.parent.name }.uniq).to eq(['circle'])
    end

    it 'keeps circle, cross, icon order inside each seat link on the staff view' do
      doc = render_map(staff_view: true)

      expect(circle_for(doc, removable).parent.element_children.map(&:name)).to eq(%w[circle path use])
      expect(circle_for(doc, overflow).parent.element_children.map(&:name)).to eq(%w[circle path use])
    end

    it 'adds the two staff legend entries' do
      expect(legend_labels(render_map(staff_view: true)))
        .to eq(['Available', 'Your seats', 'Taken', 'Wheelchair accessible', 'Removable', 'Overflow'])
    end

    it 'carries no wheelchair-in-use or transfer marker or legend label on the staff view' do
      render_map(staff_view: true)
      html = rendered.to_s

      ['seat--wheelchair-in-use', 'seat--wheelchair-transfer', 'Wheelchair in use', 'Wheelchair user, transfers']
        .each { |text| expect(html).not_to include(text), "staff map still shows #{text.inspect}" }
    end

    it 'still keeps circles out of the legend on the staff view' do
      doc = render_map(staff_view: true)

      expect(doc.css('figcaption.seat-legend circle')).to be_empty
      expect(doc.css('#seatingmap circle').size).to eq(7)
    end
  end

  context 'on the staff view of a map with only plain seats' do
    before do
      add_seat('G1', origin_x: 20)
      add_seat('G2', origin_x: 50)
    end

    it 'adds no staff legend entries' do
      expect(legend_labels(render_map(staff_view: true))).to eq(['Available', 'Your seats', 'Taken'])
    end
  end

  context 'on the staff view of a map with a plain and an overflow seat' do
    before do
      add_seat('H1', origin_x: 20)
      add_seat('H2', feature: 'overflow', block_code: 'X1', origin_x: 50)
    end

    it 'lists the staff legend entries' do
      expect(legend_labels(render_map(staff_view: true)))
        .to eq(['Available', 'Your seats', 'Taken', 'Wheelchair accessible', 'Removable', 'Overflow'])
    end
  end

  # The legend's wheelchair entry is the icon alone, in the label's ink; the
  # staff-only Removable and Overflow entries keep their circle behind the icon.
  context 'with the wheelchair legend entry' do
    before do
      add_seat('J1', zone: 'A', origin_x: 20)
      add_seat('J2', zone: 'B', feature: 'wheelchair', block_code: 'W1', origin_x: 50)
      add_seat('J3', zone: 'B', feature: 'removable', block_code: 'W1', origin_x: 80)
      add_seat('J4', zone: 'B', feature: 'overflow', block_code: 'W1', origin_x: 110)
    end

    shared_examples 'an icon-only wheelchair legend entry' do
      it 'draws the wheelchair icon with no swatch behind it' do
        item = legend_item(render_map(**locals), 'Wheelchair accessible')

        expect(item).not_to be_nil
        expect(item.css('use.seat-icon').size).to eq(1)
        expect(item.css('ellipse')).to be_empty
        expect(item.css('circle')).to be_empty
      end

      it 'marks the entry\'s svg icon-only' do
        svg = legend_item(render_map(**locals), 'Wheelchair accessible').at_css('svg')

        expect(svg['class'].split).to contain_exactly('seat-legend__swatch', 'seat-legend__swatch--icon-only')
      end

      it 'marks no other legend entry icon-only' do
        doc = render_map(**locals)

        expect(doc.css('figcaption.seat-legend .seat-legend__swatch--icon-only').size).to eq(1)
      end
    end

    shared_examples 'staff entries that keep their swatch' do
      it 'draws an ellipse swatch and the icon in the Removable and Overflow entries' do
        doc = render_map(**locals)

        %w[Removable Overflow].each do |label|
          item = legend_item(doc, label)
          expect(item).not_to be_nil, "no #{label} legend entry"
          expect(item.css('ellipse').size).to eq(1), "#{label} entry lost its swatch"
          expect(item.css('use.seat-icon').size).to eq(1), "#{label} entry lost its icon"
          expect(item.at_css('svg')['class'].split).to eq(['seat-legend__swatch'])
        end
      end
    end

    context 'on the public view of an unzoned map' do
      let(:locals) { {} }

      it_behaves_like 'an icon-only wheelchair legend entry'
    end

    context 'on the staff view of an unzoned map' do
      let(:locals) { { staff_view: true } }

      it_behaves_like 'an icon-only wheelchair legend entry'
      it_behaves_like 'staff entries that keep their swatch'
    end

    context 'on a zoned map' do
      before { seat_map.update!(present_as_zoned: true) }

      context 'on the public view' do
        let(:locals) { {} }

        it_behaves_like 'an icon-only wheelchair legend entry'
      end

      context 'on the staff view' do
        let(:locals) { { staff_view: true } }

        it_behaves_like 'an icon-only wheelchair legend entry'
        it_behaves_like 'staff entries that keep their swatch'
      end
    end
  end
end
