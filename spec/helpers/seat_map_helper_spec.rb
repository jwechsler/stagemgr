require 'rails_helper'

RSpec.describe SeatMapHelper do
  def parse(html)
    Nokogiri::XML.fragment(html.to_s)
  end

  describe '#seat_wheelchair_symbol' do
    let(:symbol) { parse(helper.seat_wheelchair_symbol).at('symbol') }

    it 'is a symbol with the id the icons use and the glyph box as its viewBox' do
      expect(symbol['id']).to eq('seat-icon-wheelchair')
      expect(symbol['viewBox']).to eq('0 0 24 24')
    end

    it 'strokes the wheelchair path in currentColor with no fill' do
      path = symbol.at('path')
      expect(path['d']).to eq(SeatMapHelper::WHEELCHAIR_PATH)
      expect(path['fill']).to eq('none')
      expect(path['stroke']).to eq('currentColor')
      expect(path['stroke-width']).to eq('2.4')
      expect(path['stroke-linecap']).to eq('round')
      expect(path['stroke-linejoin']).to eq('round')
    end
  end

  describe '#seat_circle_attributes' do
    let(:seat_map) { FactoryBot.create(:seat_map, seat_count: 0) }
    let(:plain_seat) do
      FactoryBot.create(:seat, seat_map: seat_map, location: 'B7', zone: 'B', origin_x: 120, origin_y: 45, width: 9)
    end
    let(:wheelchair_seat) do
      FactoryBot.create(:seat, seat_map: seat_map, location: 'A1', zone: 'A', feature: 'wheelchair')
    end

    def assignment(seat, id)
      SeatAssignment.new(seat: seat).tap { |sa| sa.id = id }
    end

    it 'gives an unzoned seat its state class, geometry and data attributes and no style' do
      attrs = helper.seat_circle_attributes(assignment(plain_seat, 42), 'available', seat_map, false)

      expect(attrs).to eq(class: 'seat available', cx: '120', cy: '45', r: '9',
                          'data-status': 'available', 'data-assignment-id': '42',
                          'data-accessible': 'false', 'data-location': 'B7', 'data-zone': 'B', style: nil)
    end

    it 'adds seat--zoned and the zone fill property on a zoned map' do
      wheelchair_seat # zones A and B on the map: B is the second colour
      attrs = helper.seat_circle_attributes(assignment(plain_seat, 42), 'unavailable', seat_map, true)

      expect(attrs[:class]).to eq('seat unavailable seat--zoned')
      expect(attrs[:style]).to eq("--zone-fill:#{ZoneHelper::ZONE_PALETTE[1]}")
      expect(attrs[:'data-status']).to eq('unavailable')
    end

    it 'writes data-accessible as the string "true" for a wheelchair seat' do
      attrs = helper.seat_circle_attributes(assignment(wheelchair_seat, 7), 'assigned', seat_map, false)

      expect(attrs[:'data-accessible']).to eq('true')
      expect(attrs[:class]).to eq('seat assigned')
    end
  end

  describe '#seat_x_mark' do
    it 'draws both arms 0.35 r from the centre with a stroke 0.18 r wide' do
      path = parse(helper.seat_x_mark(100, 50, 10)).at('path')

      expect(path['class']).to eq('seat-x')
      expect(path['d']).to eq('M96.5 46.5L103.5 53.5M96.5 53.5L103.5 46.5')
      expect(path['stroke-width']).to eq('1.8')
    end

    it 'writes whole numbers without a trailing .0' do
      d = parse(helper.seat_x_mark(12, 12, 20)).at('path')['d']

      expect(d).to eq('M5 5L19 19M5 19L19 5')
      expect(d).not_to include('.0')
    end
  end

  describe '#seat_wheelchair_icon' do
    let(:icon) { parse(helper.seat_wheelchair_icon(100, 50, 10)).at('use') }

    it 'centres a 1.4 r square on the seat' do
      expect(icon['class']).to eq('seat-icon')
      expect(icon['x']).to eq('93')
      expect(icon['y']).to eq('43')
      expect(icon['width']).to eq('14')
      expect(icon['height']).to eq('14')
    end

    it 'points both href and xlink:href at the symbol' do
      html = helper.seat_wheelchair_icon(100, 50, 10).to_s

      expect(html).to include('href="#seat-icon-wheelchair"')
      expect(html).to include('xlink:href="#seat-icon-wheelchair"')
    end

    it 'rounds fractional geometry to two decimals' do
      odd = parse(helper.seat_wheelchair_icon(10, 10, 3)).at('use')

      expect(odd['width']).to eq('4.2')
      expect(odd['x']).to eq('7.9')
    end
  end

  describe '#seat_legend_swatch' do
    it 'draws an ellipse with the seat classes, never a circle the seat scripts would bind to' do
      html = helper.seat_legend_swatch('unavailable').to_s
      fragment = parse(html)

      expect(fragment.at('ellipse')['class']).to eq('seat unavailable')
      expect(fragment.at('ellipse')['style']).to be_nil
      expect(html).not_to include('<circle')
    end

    it 'fills a zone swatch with the zone colour' do
      seat_map = FactoryBot.create(:seat_map, seat_count: 0)
      FactoryBot.create(:seat, seat_map: seat_map, zone: 'A')
      ellipse = parse(helper.seat_legend_swatch('available', zone: 'A', seat_map: seat_map)).at('ellipse')

      expect(ellipse['class']).to eq('seat available seat--zoned')
      expect(ellipse['style']).to eq("--zone-fill:#{ZoneHelper::ZONE_PALETTE[0]}")
    end
  end

  # The seat map editor (feature_glyphs.js) and the live maps (this helper)
  # each carry a copy of the wheelchair artwork. This guards against the two
  # copies drifting apart: it reads the JS constants as plain text, joining
  # the single-quoted pieces of WHEELCHAIR_PATH, and compares them.
  describe 'glyph constants' do
    let(:source) { Rails.root.join('app/javascript/seat_map_editor/feature_glyphs.js').read }

    it 'match GLYPH_BOX and GLYPH_STROKE_WIDTH in feature_glyphs.js' do
      expect(source[/export const GLYPH_BOX = ([\d.]+)/, 1]).to eq(SeatMapHelper::SEAT_GLYPH_BOX.to_s)
      expect(source[/export const GLYPH_STROKE_WIDTH = ([\d.]+)/, 1])
        .to eq(SeatMapHelper::SEAT_GLYPH_STROKE_WIDTH.to_s)
    end

    it 'match WHEELCHAIR_PATH in feature_glyphs.js' do
      statement = source[/export const WHEELCHAIR_PATH\s*=(?<rhs>.*?)(?:\n\s*\n|\nexport|\z)/m, :rhs]
      expect(statement).not_to be_nil, 'feature_glyphs.js has no WHEELCHAIR_PATH'
      js_path = statement.lines.map { |line| line.sub(%r{//.*$}, '') }.join.scan(/'([^']*)'/).join

      expect(js_path).to eq(SeatMapHelper::WHEELCHAIR_PATH)
    end
  end
end
