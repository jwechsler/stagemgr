require 'rails_helper'

# The pickup and in-person-sales clauses on the public order pages. At the home
# location (or with no location at all) they speak in the house's voice and use
# the house's facts, which TheaterInfo reads from the home location and then the
# `test:` sentinels in config/server.yml.example. At an away location they name
# that building and its own facts, and never the house's.
RSpec.describe TicketOrdersHelper, type: :helper do
  let(:house_address) { '1 EXAMPLE ST, TESTCITY, IL 60657' }
  let(:house_window) { 'PICKUPWINDOW.TEST' }
  let!(:home) { FactoryBot.create(:location, name: 'Home Building', home: true) }

  def order_at(location)
    venue = FactoryBot.create(:venue, location: location)
    production = FactoryBot.create(:production, venue: venue)
    TicketOrder.new(performance: FactoryBot.create(:performance, production: production))
  end

  def away(**attrs)
    FactoryBot.create(:location, name: 'Annex Hall', **attrs)
  end

  describe '#ticket_pickup_place' do
    context 'at the home location' do
      it 'uses the configured house address and pickup window' do
        expect(helper.ticket_pickup_place(order_at(home)))
          .to eq("at our box office at #{house_address} #{house_window}")
      end

      it "prefers the home location's own address and window over the config" do
        home.update!(street_address: '9 Home Rd', city_state_zip: 'Hometown, IL 60600',
                     pickup_window_text: 'from noon')

        expect(helper.ticket_pickup_place(order_at(home)))
          .to eq('at our box office at 9 Home Rd, Hometown, IL 60600 from noon')
      end

      it 'names a custom pickup point' do
        home.update!(pickup_point: 'front desk')

        expect(helper.ticket_pickup_place(order_at(home)))
          .to eq("at our front desk at #{house_address} #{house_window}")
      end
    end

    it 'falls back to the house facts when the production has no venue' do
      order = order_at(home)
      order.performance.production.update_column(:venue_id, nil)
      order.performance.production.reload

      expect(helper.ticket_pickup_place(order))
        .to eq("at our box office at #{house_address} #{house_window}")
    end

    context 'at an away location' do
      it 'names the location, its address and its pickup window' do
        location = away(street_address: '5 Far St', city_state_zip: 'Elsewhere, IL 60000',
                        pickup_window_text: 'one hour before curtain')

        expect(helper.ticket_pickup_place(order_at(location)))
          .to eq('at the box office at Annex Hall, 5 Far St, Elsewhere, IL 60000 one hour before curtain')
      end

      it 'names the address alone when there is no pickup window' do
        location = away(street_address: '5 Far St', city_state_zip: 'Elsewhere, IL 60000')

        expect(helper.ticket_pickup_place(order_at(location)))
          .to eq('at the box office at Annex Hall, 5 Far St, Elsewhere, IL 60000')
      end

      it 'names the pickup window alone when there is no address' do
        location = away(pickup_window_text: 'one hour before curtain')

        expect(helper.ticket_pickup_place(order_at(location)))
          .to eq('at the box office at Annex Hall one hour before curtain')
      end

      it 'names only the location when it has neither' do
        expect(helper.ticket_pickup_place(order_at(away))).to eq('at the box office at Annex Hall')
      end

      it 'names a custom pickup point' do
        location = away(pickup_point: 'front desk')

        expect(helper.ticket_pickup_place(order_at(location))).to eq('at the front desk at Annex Hall')
      end

      it "never mentions the house's address or pickup window" do
        home.update!(street_address: '9 Home Rd', pickup_window_text: 'from noon')
        result = helper.ticket_pickup_place(order_at(away))

        expect(result).not_to include('9 Home Rd', 'from noon', 'EXAMPLE ST', house_window)
        expect(result).not_to include('our ')
      end
    end
  end

  describe '#in_person_sales_place' do
    it 'names our theater and the configured house address at home' do
      expect(helper.in_person_sales_place(order_at(home)))
        .to eq("at our theater, located at #{house_address}")
    end

    it "prefers the home location's own address over the config" do
      home.update!(street_address: '9 Home Rd', city_state_zip: 'Hometown, IL 60600')

      expect(helper.in_person_sales_place(order_at(home)))
        .to eq('at our theater, located at 9 Home Rd, Hometown, IL 60600')
    end

    it 'uses the house address when the production has no venue' do
      order = order_at(home)
      order.performance.production.update_column(:venue_id, nil)
      order.performance.production.reload

      expect(helper.in_person_sales_place(order)).to eq("at our theater, located at #{house_address}")
    end

    it 'is unaffected by a custom pickup point' do
      home.update!(pickup_point: 'front desk')

      expect(helper.in_person_sales_place(order_at(home)))
        .to eq("at our theater, located at #{house_address}")
    end

    it 'names an away location and its address' do
      location = away(street_address: '5 Far St', city_state_zip: 'Elsewhere, IL 60000',
                      pickup_window_text: 'one hour before curtain', pickup_point: 'front desk')

      expect(helper.in_person_sales_place(order_at(location)))
        .to eq('at Annex Hall, located at 5 Far St, Elsewhere, IL 60000')
    end

    it 'names an away location alone when it has no address' do
      location = away(pickup_window_text: 'one hour before curtain')

      expect(helper.in_person_sales_place(order_at(location))).to eq('at Annex Hall')
    end

    it "never mentions the house's address at an away location" do
      home.update!(street_address: '9 Home Rd')
      result = helper.in_person_sales_place(order_at(away))

      expect(result).not_to include('9 Home Rd', 'EXAMPLE ST', 'our theater')
    end
  end
end
