# spec/controllers/current_user/accounts_controller_spec.rb
require 'rails_helper'

RSpec.describe CurrentUser::AccountsController, type: :controller do
  def theater_user_for(production)
    user = FactoryBot.create(:user)
    user.theaters << production.theater
    user
  end

  describe '#show house counts' do
    it 'excludes Inactive performances from the house count listing' do
      production = FactoryBot.create(:production, capacity: 50)
      active = FactoryBot.create(:general_admission, production: production,
                                                     performance_date: Date.current + 1.day)
      inactive = FactoryBot.create(:general_admission, production: production,
                                                       performance_date: Date.current + 2.days,
                                                       status: Performance::INACTIVE)
      allow(controller).to receive(:current_user).and_return(theater_user_for(production))

      get :show

      listed = assigns(:house_counts).map(&:performance)
      expect(listed).to include(active)
      expect(listed).not_to include(inactive)
    end
  end

  describe '#show net sales to date' do
    # Derived exactly as the controller derives the weekly chart's cut-off, so
    # no example depends on the day of the week it runs.
    let(:last_sunday) { Date.current.beginning_of_week(:monday) - 1.day }

    def production_for(theater_class, **attrs)
      theater = FactoryBot.create(:theater, theater_class: theater_class)
      FactoryBot.create(:production, theater: theater, **attrs)
    end

    def sale(production, day, gross, fees = 0)
      FactoryBot.create(:rate_of_sale, production: production, day_of_sale: day,
                                       gross_sales: gross, processing_fees: fees)
    end

    def log_in(user)
      allow(controller).to receive(:current_user).and_return(user)
    end

    def net_rows
      assigns(:net_to_date).to_h { |row| [row[:production], row[:net]] }
    end

    context 'when an administrator' do
      before { log_in(FactoryBot.create(:admin_user)) }

      it 'sums gross less fees over every row of default and co-produced shows only' do
        default_show = production_for(Theater::DEFAULT)
        copro_show = production_for(Theater::COPRO)
        visiting_show = production_for(Theater::VISITING)
        sale(default_show, last_sunday - 200.days, 100, 10)
        sale(default_show, last_sunday, 50, 5)
        sale(default_show, Date.current, 20, 2)
        sale(copro_show, last_sunday, 30, 3)
        sale(visiting_show, last_sunday, 500, 50)

        get :show

        expect(net_rows).to eq(default_show => BigDecimal('153'), copro_show => BigDecimal('27'))
      end

      it 'keeps active, private and recently closed shows and drops inactive and long-closed ones' do
        active = production_for(Theater::DEFAULT)
        private_show = production_for(Theater::DEFAULT, status: Production::PRIVATE)
        closed_recently = production_for(Theater::DEFAULT, closing_at: Date.current - 10.days)
        inactive = production_for(Theater::DEFAULT, status: Production::INACTIVE)
        closed_long_ago = production_for(Theater::DEFAULT, closing_at: Date.current - 31.days)
        [active, private_show, closed_recently, inactive, closed_long_ago].each do |production|
          sale(production, last_sunday, 40, 4)
        end

        get :show

        expect(net_rows.keys).to contain_exactly(active, private_show, closed_recently)
      end

      it 'counts a row with no processing fees as zero fees' do
        production = production_for(Theater::DEFAULT)
        sale(production, last_sunday, 40, 4)
        # Validation requires processing_fees; legacy rows may still lack them.
        # Dated today so neither the chart nor the past-seven-days table reads it.
        sale(production, Date.current, 25).update_column(:processing_fees, nil)

        get :show

        expect(net_rows).to eq(production => BigDecimal('61'))
      end

      it 'sorts by net descending and reports each production its latest day of sale' do
        small = production_for(Theater::DEFAULT)
        large = production_for(Theater::DEFAULT)
        middle = production_for(Theater::COPRO)
        sale(small, last_sunday - 14.days, 10)
        sale(large, last_sunday - 21.days, 400)
        sale(large, Date.current, 100)
        sale(middle, last_sunday, 200)

        get :show

        rows = assigns(:net_to_date)
        expect(rows.pluck(:production)).to eq([large, middle, small])
        expect(rows.pluck(:through)).to eq([Date.current, last_sunday, last_sunday - 14.days])
      end

      it 'covers the same productions as the weekly Net Sales chart' do
        shows = [production_for(Theater::DEFAULT), production_for(Theater::COPRO),
                 production_for(Theater::DEFAULT, status: Production::PRIVATE)]
        shows.each { |production| sale(production, last_sunday, 60, 6) }
        excluded = production_for(Theater::VISITING)
        sale(excluded, last_sunday, 60, 6)

        get :show

        chart_names = assigns(:weekly_sales_data).pluck(:name)
        table_names = assigns(:net_to_date).map { |row| row[:production].name }
        expect(chart_names).to match_array(table_names)
        expect(table_names).to match_array(shows.map(&:name))
      end
    end

    context 'when a theater user' do
      it "sees their own theater's production of any class and not another theater's" do
        own = production_for(Theater::VISITING)
        other = production_for(Theater::DEFAULT)
        sale(own, last_sunday, 80, 8)
        sale(other, last_sunday, 90, 9)
        log_in(theater_user_for(own))

        get :show

        expect(net_rows).to eq(own => BigDecimal('72'))
      end
    end

    context 'when rendered' do
      render_views

      let(:yesterday) { Date.current - 1.day }

      def page
        Capybara.string(response.body)
      end

      def net_table
        page.find('h6', text: 'Net Sales to Date').find(:xpath, 'following-sibling::table[1]')
      end

      it 'lists each net in currency, a Total row and the latest date for two productions' do
        first = production_for(Theater::DEFAULT, name: 'Alpha Show')
        second = production_for(Theater::COPRO, name: 'Beta Show')
        sale(first, last_sunday - 7.days, 1500, 100)
        sale(first, yesterday, 250.5, 10)
        sale(second, last_sunday, 300, 25.25)
        log_in(FactoryBot.create(:admin_user))

        get :show

        expect(net_table).to have_css('tbody tr', text: /Alpha Show\s*\$1,640\.50/)
        expect(net_table).to have_css('tbody tr', text: /Beta Show\s*\$274\.75/)
        expect(net_table).to have_css('tfoot tr', text: /Total\s*\$1,915\.25/)
        expect(page).to have_css('p.help-text', text: "Through #{yesterday.strftime('%m/%d/%Y')}")
      end

      it 'omits the Total row for a single production' do
        production = production_for(Theater::DEFAULT, name: 'Solo Show')
        sale(production, yesterday, 120, 20)
        log_in(theater_user_for(production))

        get :show

        expect(net_table).to have_css('tbody tr', text: /Solo Show\s*\$100\.00/)
        expect(net_table).to have_no_css('tfoot')
        expect(net_table).to have_no_text('Total')
        expect(page).to have_text("Through #{yesterday.strftime('%m/%d/%Y')}")
      end

      it 'shows no net table when no production is charted' do
        production = production_for(Theater::DEFAULT, status: Production::INACTIVE, name: 'Dark Show')
        sale(production, yesterday, 120, 20)
        log_in(theater_user_for(production))

        get :show

        expect(page).to have_text('Rate of Sale: Past Seven Days')
        expect(page).to have_no_text('Net Sales to Date')
        expect(page).to have_no_text('Through ')
      end
    end
  end
end
