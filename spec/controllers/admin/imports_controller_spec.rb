require 'rails_helper'

RSpec.describe Admin::ImportsController, type: :controller do
  let(:admin_user) { FactoryBot.create(:admin_user) }
  let(:expected_order) { ['Import Alpha', 'Import Zeta', 'Import Beta', 'Import Gamma'] }
  let(:inactive_names) { ['Import Dark Default', 'Import Dark Copro', 'Import Dark Visiting'] }

  before do
    allow(controller).to receive(:current_user).and_return(admin_user)
    [
      ['Import Zeta', Theater::DEFAULT, Theater::ACTIVE],
      ['Import Gamma', Theater::RESIDENT, Theater::ACTIVE],
      ['Import Alpha', Theater::COPRO, Theater::ACTIVE],
      ['Import Beta', Theater::VISITING, Theater::ACTIVE],
      ['Import Dark Default', Theater::DEFAULT, Theater::INACTIVE],
      ['Import Dark Copro', Theater::COPRO, Theater::INACTIVE],
      ['Import Dark Visiting', Theater::VISITING, Theater::INACTIVE]
    ].each do |name, klass, status|
      FactoryBot.create(:theater, name: name, theater_class: klass, status: status)
    end
  end

  # Other setup may create theaters (a default theater); compare only the ones created here.
  def created_names(names)
    names & (expected_order + inactive_names)
  end

  describe 'GET index' do
    it 'assigns active theaters with producing theaters first, each group by name' do
      get :index

      assigned = assigns(:theaters).map(&:name)
      expect(created_names(assigned)).to eq(expected_order)
    end

    it 'omits inactive theaters, including inactive Default and Co-production ones' do
      get :index

      expect(assigns(:theaters).map(&:name)).not_to include(*inactive_names)
      expect(assigns(:theaters).map(&:status).uniq).to eq([Theater::ACTIVE])
    end

    it 'puts every producing theater ahead of every other class' do
      get :index

      classes = assigns(:theaters).map { |t| Theater::PRODUCING_CLASSES.include?(t.theater_class) }
      expect(classes).to eq(classes.sort_by { |producing| producing ? 0 : 1 })
    end

    context 'with rendered views' do
      render_views

      it 'lists the theaters in producing-first order in each of the three Associate to Theater selects' do
        get :index

        selects = Nokogiri::HTML(response.body).css('select[name="theater[theater_id]"]')
        expect(selects.size).to eq(3)
        selects.each do |select|
          expect(created_names(select.css('option').map(&:text))).to eq(expected_order)
        end
      end
    end
  end
end
