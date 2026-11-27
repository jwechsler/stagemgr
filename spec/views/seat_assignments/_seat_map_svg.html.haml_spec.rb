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

  def render_map
    performance.reload # drop the assignments cached before a state change, as a fresh request would
    render partial: 'seat_assignments/seat_map_svg', locals: { performance: performance, order_uuid: order_uuid }
    Nokogiri::HTML.fragment(rendered)
  end

  def circle_for(doc, seat)
    doc.at_css("#seatingmap circle.seat[data-location='#{seat.location}']")
  end

  def legend_labels(doc)
    doc.css('figcaption.seat-legend .seat-legend__label').map(&:text)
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

    it 'gives wheelchair and removable seats the icon, and overflow and plain seats none' do
      doc = render_map

      expect(circle_for(doc, wheelchair).parent.css('use.seat-icon').size).to eq(1)
      expect(circle_for(doc, removable).parent.css('use.seat-icon').size).to eq(1)
      expect(circle_for(doc, overflow).parent.css('use.seat-icon')).to be_empty
      expect(circle_for(doc, plain).parent.css('use.seat-icon')).to be_empty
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
      expect(doc.css('figcaption.seat-legend ellipse').size).to eq(4)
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

  context 'with no accessible seat' do
    before do
      add_seat('C1', origin_x: 20)
      add_seat('C2', feature: 'overflow', block_code: 'X1', origin_x: 50)
    end

    it 'leaves out the wheelchair symbol, icons and legend entry' do
      doc = render_map

      expect(doc.css('symbol#seat-icon-wheelchair')).to be_empty
      expect(doc.css('defs')).to be_empty
      expect(doc.css('use.seat-icon')).to be_empty
      expect(legend_labels(doc)).to eq(['Available', 'Your seats', 'Taken'])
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
end
