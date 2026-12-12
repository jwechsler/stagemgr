require 'rails_helper'

# config.x.rand_clause is set to `1` in the test environment (see
# config/environments/test.rb), so Production.additional_upcoming_scope's
# `order(Rails.configuration.x.rand_clause)` resolves to `ORDER BY 1`, i.e. by
# id/creation order. That makes the walk order in #additional_upcoming_entries
# deterministic for these specs.
RSpec.describe 'Production.additional_upcoming_entries' do
  # Created first, so Theater.default_theater is this one.
  let!(:default_theater) { FactoryBot.create(:theater, theater_class: Theater::DEFAULT) }
  let!(:home_location) { FactoryBot.create(:location, home: true, name: 'Main Building') }
  let(:home_venue) { FactoryBot.create(:venue, location: home_location) }
  let(:annex) { FactoryBot.create(:location, name: 'Annex Hall') }
  let(:annex_venue) { FactoryBot.create(:venue, location: annex) }
  let(:third_location) { FactoryBot.create(:location, name: 'Third Street Hall') }
  let(:third_venue) { FactoryBot.create(:venue, location: third_location) }
  let(:copro_theater) { FactoryBot.create(:theater, theater_class: Theater::COPRO) }
  let(:visiting_theater) { FactoryBot.create(:theater, theater_class: Theater::VISITING) }
  let(:other_visiting_theater) { FactoryBot.create(:theater, theater_class: Theater::VISITING) }

  let(:address) { FactoryBot.create(:address) }
  let(:order) { order_for(theater: default_theater, venue: home_venue) }

  # An order for a performance of a show by +theater+ at +venue+. The order's
  # own show is left out of the results by the address exclusion.
  def order_for(theater:, venue:)
    production = eligible_production(theater: theater, venue: venue)
    performance = FactoryBot.create(:performance, production: production)
    FactoryBot.create(:ticket_order, address: address, performance: performance)
  end

  def eligible_production(**attrs)
    FactoryBot.create(:production, {
      theater: default_theater,
      venue: home_venue,
      status: Production::ACTIVE,
      production_class: Production::PRIMETIME,
      opening_at: Date.current,
      first_preview_at: Date.current,
      closing_at: Time.current.end_of_week + 2.weeks
    }.merge(attrs))
  end

  describe 'active festival collapse' do
    it 'collapses multiple members of an active festival into a single Festival entry, keeping standalone shows' do
      order
      festival = FactoryBot.create(:festival, status: Festival::ACTIVE)
      first_member = eligible_production(festival: festival)
      second_member = eligible_production(festival: festival)
      standalone = eligible_production

      entries = Production.additional_upcoming_entries(order)

      expect(entries).to include(festival)
      expect(entries).to include(standalone)
      expect(entries).not_to include(first_member)
      expect(entries).not_to include(second_member)
      expect(entries.count { |entry| entry.is_a?(Festival) }).to eq(1)
    end
  end

  describe 'inactive festival pass-through' do
    it 'keeps members of an inactive festival as plain productions rather than collapsing them' do
      order
      inactive_festival = FactoryBot.create(:festival, status: Festival::INACTIVE)
      member_one = eligible_production(festival: inactive_festival)
      member_two = eligible_production(festival: inactive_festival)

      entries = Production.additional_upcoming_entries(order)

      expect(entries).to include(member_one, member_two)
      expect(entries).not_to include(inactive_festival)
    end
  end

  describe 'cap of 3' do
    it 'never returns more than 3 entries' do
      order
      4.times { eligible_production }

      entries = Production.additional_upcoming_entries(order)

      expect(entries.size).to eq(3)
    end

    it 'counts a collapsed festival as a single slot toward the cap' do
      order
      festival = FactoryBot.create(:festival, status: Festival::ACTIVE)
      3.times { eligible_production(festival: festival) }
      standalone_one = eligible_production
      standalone_two = eligible_production

      entries = Production.additional_upcoming_entries(order)

      expect(entries.size).to eq(3)
      expect(entries).to include(festival, standalone_one, standalone_two)
    end
  end

  describe 'address exclusion' do
    it 'excludes productions the address already has an order against, same as the legacy lottery' do
      already_seen = eligible_production
      performance = FactoryBot.create(:performance, production: already_seen)
      FactoryBot.create(:ticket_order, address: address, performance: performance)
      other = eligible_production

      entries = Production.additional_upcoming_entries(order)

      expect(entries).not_to include(already_seen)
      expect(entries).to include(other)
    end

    it "excludes the order's own production" do
      entries = Production.additional_upcoming_entries(order)

      expect(entries).not_to include(order.performance.production)
    end
  end

  describe 'existing eligibility rules' do
    it 'leaves out shows that are not Primetime, not visible, closed or opening too far ahead' do
      order
      kept = eligible_production
      not_primetime = eligible_production(production_class: Production::EXTERNAL)
      inactive = eligible_production(status: Production::INACTIVE)
      closing_this_week = eligible_production(closing_at: Time.current.end_of_week - 1.day)
      opening_later = eligible_production(opening_at: 4.months.from_now, first_preview_at: 4.months.from_now,
                                          closing_at: 5.months.from_now)

      entries = Production.additional_upcoming_entries(order)

      expect(entries).to include(kept)
      expect(entries).not_to include(not_primetime, inactive, closing_this_week, opening_later)
    end
  end

  describe 'the candidate pool' do
    it 'includes a show by another company at the order location' do
      order
      neighbour = eligible_production(theater: visiting_theater, venue: home_venue)

      expect(Production.additional_upcoming_entries(order)).to include(neighbour)
    end

    it "includes the order company's show at another location" do
      order
      touring = eligible_production(theater: default_theater, venue: annex_venue)

      expect(Production.additional_upcoming_entries(order)).to include(touring)
    end

    it 'excludes a visiting company show at another location' do
      order
      stranger = eligible_production(theater: visiting_theater, venue: annex_venue)

      expect(Production.additional_upcoming_entries(order)).not_to include(stranger)
    end

    it "includes a Co-production theater's show at another location for a Default theater's order" do
      order
      copro_show = eligible_production(theater: copro_theater, venue: annex_venue)

      expect(Production.additional_upcoming_entries(order)).to include(copro_show)
    end

    it "includes the Default theater's show at another location for a Co-production theater's order" do
      copro_order = order_for(theater: copro_theater, venue: home_venue)
      default_show = eligible_production(theater: default_theater, venue: annex_venue)

      expect(Production.additional_upcoming_entries(copro_order)).to include(default_show)
    end

    context 'for a visiting company order' do
      let(:order) { order_for(theater: visiting_theater, venue: home_venue) }

      it 'includes Default and Co-production shows at another location' do
        order
        default_show = eligible_production(theater: default_theater, venue: annex_venue)
        copro_show = eligible_production(theater: copro_theater, venue: annex_venue)

        expect(Production.additional_upcoming_entries(order)).to include(default_show, copro_show)
      end

      it "includes the visiting company's own show elsewhere and other companies' shows at its location" do
        order
        own_elsewhere = eligible_production(theater: visiting_theater, venue: annex_venue)
        neighbour = eligible_production(theater: other_visiting_theater, venue: home_venue)

        expect(Production.additional_upcoming_entries(order)).to include(own_elsewhere, neighbour)
      end

      it "excludes a different visiting company's show at another location" do
        order
        other_elsewhere = eligible_production(theater: other_visiting_theater, venue: annex_venue)

        expect(Production.additional_upcoming_entries(order)).not_to include(other_elsewhere)
      end
    end

    it 'offers both the same-location show and the producing theater show elsewhere as candidates' do
      order
      elsewhere = eligible_production(theater: default_theater, venue: annex_venue)
      here = eligible_production(theater: visiting_theater, venue: home_venue)

      expect(Production.additional_upcoming_entries(order)).to contain_exactly(here, elsewhere)
    end

    it 'offers both the annex show and the home show as candidates for an order at the annex' do
      annex_order = order_for(theater: default_theater, venue: annex_venue)
      at_home = eligible_production(theater: default_theater, venue: home_venue)
      at_annex = eligible_production(theater: visiting_theater, venue: annex_venue)

      expect(Production.additional_upcoming_entries(annex_order)).to contain_exactly(at_annex, at_home)
    end
  end

  describe 'locations where a producing theater has a show' do
    let(:away_order) { order_for(theater: visiting_theater, venue: annex_venue) }

    it 'includes a visiting company show at a location where the Default theater has a show in the window' do
      default_at_home = eligible_production(theater: default_theater, venue: home_venue)
      visiting_at_home = eligible_production(theater: other_visiting_theater, venue: FactoryBot.create(:venue, location: home_location))

      entries = Production.additional_upcoming_entries(away_order)

      expect(entries).to include(visiting_at_home, default_at_home)
    end

    it 'leaves out the visiting show when the producing show is closed' do
      eligible_production(theater: default_theater, venue: home_venue,
                          closing_at: Time.current.end_of_week - 1.day)
      visiting_at_home = eligible_production(theater: other_visiting_theater, venue: home_venue)

      expect(Production.additional_upcoming_entries(away_order)).not_to include(visiting_at_home)
    end

    it 'leaves out the visiting show when the producing show opens beyond the horizon' do
      eligible_production(theater: default_theater, venue: home_venue,
                          opening_at: 4.months.from_now, first_preview_at: 4.months.from_now,
                          closing_at: 5.months.from_now)
      visiting_at_home = eligible_production(theater: other_visiting_theater, venue: home_venue)

      expect(Production.additional_upcoming_entries(away_order)).not_to include(visiting_at_home)
    end

    it 'leaves out the visiting show when the producing show is not visible' do
      eligible_production(theater: default_theater, venue: home_venue, status: Production::INACTIVE)
      visiting_at_home = eligible_production(theater: other_visiting_theater, venue: home_venue)

      expect(Production.additional_upcoming_entries(away_order)).not_to include(visiting_at_home)
    end

    it 'leaves out a visiting show at a location where no producing theater has a show' do
      eligible_production(theater: default_theater, venue: home_venue)
      visiting_at_third = eligible_production(theater: other_visiting_theater, venue: third_venue)

      expect(Production.additional_upcoming_entries(away_order)).not_to include(visiting_at_third)
    end

    it 'still counts the location when the buyer already ordered the producing show there' do
      bought = eligible_production(theater: default_theater, venue: home_venue)
      FactoryBot.create(:ticket_order, address: address,
                                       performance: FactoryBot.create(:performance, production: bought))
      visiting_at_home = eligible_production(theater: other_visiting_theater, venue: home_venue)

      entries = Production.additional_upcoming_entries(away_order)

      expect(entries).to include(visiting_at_home)
      expect(entries).not_to include(bought)
    end

    it "counts a Co-production theater's show the same way" do
      eligible_production(theater: copro_theater, venue: third_venue)
      visiting_at_third = eligible_production(theater: other_visiting_theater, venue: third_venue)

      expect(Production.additional_upcoming_entries(away_order)).to include(visiting_at_third)
    end

    it 'excludes a visiting show at a producing location that the buyer already ordered' do
      eligible_production(theater: default_theater, venue: home_venue)
      seen = eligible_production(theater: other_visiting_theater, venue: home_venue)
      FactoryBot.create(:ticket_order, address: address,
                                       performance: FactoryBot.create(:performance, production: seen))
      unseen = eligible_production(theater: visiting_theater, venue: home_venue)

      entries = Production.additional_upcoming_entries(away_order)

      expect(entries).not_to include(seen)
      expect(entries).to include(unseen)
    end
  end

  describe 'the location keyword' do
    it 'draws from the location passed in rather than the order location' do
      order
      visiting_at_annex = eligible_production(theater: visiting_theater, venue: annex_venue)
      visiting_at_third = eligible_production(theater: other_visiting_theater, venue: third_venue)

      entries = Production.additional_upcoming_entries(order, location: annex)

      expect(entries).to include(visiting_at_annex)
      expect(entries).not_to include(visiting_at_third)
    end

    it 'uses the order location when no location is passed' do
      order
      visiting_at_annex = eligible_production(theater: visiting_theater, venue: annex_venue)
      visiting_at_home = eligible_production(theater: other_visiting_theater, venue: home_venue)

      entries = Production.additional_upcoming_entries(order)

      expect(entries).to include(visiting_at_home)
      expect(entries).not_to include(visiting_at_annex)
    end
  end

  describe 'an order with no performance' do
    let(:order) { FactoryBot.create(:flex_pass_order, address: address, skip_line_item: true) }

    it 'uses the home location and the producing theaters' do
      expect(order.theater).to be_nil

      default_elsewhere = eligible_production(theater: default_theater, venue: annex_venue)
      visiting_here = eligible_production(theater: visiting_theater, venue: home_venue)
      visiting_elsewhere = eligible_production(theater: visiting_theater, venue: annex_venue)

      entries = Production.additional_upcoming_entries(order)

      # The annex counts as a producing location (the Default theater plays
      # there), so the visiting show at the annex is offered too.
      expect(entries).to contain_exactly(visiting_here, default_elsewhere, visiting_elsewhere)
      expect(Production.upcoming_location_for(order)).to eq(home_location)
    end
  end
end
