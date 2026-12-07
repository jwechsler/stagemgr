require 'rails_helper'

RSpec.describe Admin::LocationsController, type: :controller do
  render_views

  let(:admin_user)      { FactoryBot.create(:admin_user) }
  let(:box_office_user) { FactoryBot.create(:user, is_box_office_user: true) }
  let(:theater_user)    { FactoryBot.create(:user) }

  let!(:location) { FactoryBot.create(:location, name: 'Main Building', home: true, pickup_point: 'box office') }

  let(:valid_params) do
    { location: { name: 'Annex', street_address: '100 Side St', city_state_zip: 'Chicago, IL 60657',
                  pickup_point: 'front desk', pickup_window_text: 'an hour before curtain',
                  doors_open_minutes_before: '30' } }
  end

  shared_examples 'a location manager' do
    describe 'GET #index' do
      it 'lists the locations' do
        get :index

        expect(response).to have_http_status(:ok)
        expect(response.body).to include('Main Building')
      end
    end

    describe 'GET #show' do
      it 'renders the location' do
        get :show, params: { id: location.id }

        expect(response).to have_http_status(:ok)
        expect(response.body).to include('Main Building')
      end
    end

    describe 'GET #new' do
      it 'renders the new form' do
        get :new

        expect(response).to have_http_status(:ok)
      end
    end

    describe 'GET #edit' do
      it 'renders the edit form' do
        get :edit, params: { id: location.id }

        expect(response).to have_http_status(:ok)
        expect(response.body).to include('Main Building')
      end
    end

    describe 'POST #create' do
      it 'creates the location and redirects to it' do
        expect { post :create, params: valid_params }.to change(Location, :count).by(1)

        created = Location.find_by!(name: 'Annex')
        expect(created.pickup_point).to eq('front desk')
        expect(created.doors_open_minutes_before).to eq(30)
        expect(response).to redirect_to(admin_location_path(created))
        expect(flash[:notice]).to eq('Location was successfully created.')
      end

      it 're-renders the form and creates nothing when the name is blank' do
        expect do
          post :create, params: { location: valid_params[:location].merge(name: '') }
        end.not_to change(Location, :count)

        expect(response).to render_template(:new)
      end
    end

    describe 'PATCH #update' do
      it 'updates the location and redirects to it' do
        patch :update, params: { id: location.id, location: { name: 'Renamed Building' } }

        expect(location.reload.name).to eq('Renamed Building')
        expect(response).to redirect_to(admin_location_path(location))
      end

      it 're-renders the form and keeps the record when the pickup point is blanked' do
        patch :update, params: { id: location.id, location: { pickup_point: '' } }

        expect(response).to render_template(:edit)
        expect(location.reload.pickup_point).to eq('box office')
      end
    end
  end

  describe 'as an admin' do
    before { allow(controller).to receive(:current_user).and_return(admin_user) }

    it_behaves_like 'a location manager'
  end

  describe 'as a box office user' do
    before { allow(controller).to receive(:current_user).and_return(box_office_user) }

    it_behaves_like 'a location manager'
  end

  describe 'the show page block list' do
    before { allow(controller).to receive(:current_user).and_return(box_office_user) }

    let!(:stage) { FactoryBot.create(:venue, name: 'Stage Two', location: location) }
    let!(:studio) { FactoryBot.create(:venue, name: 'Studio One', location: location) }
    let!(:first_block) { FactoryBot.create(:visit_block, location: location, title: 'Parking help') }
    let!(:second_block) do
      FactoryBot.create(:visit_block, :seating_policy, location: location, title: 'Seating rules')
    end
    let!(:third_block) do
      FactoryBot.create(:visit_block, location: location, title: 'Bar menu', venues: [studio, stage])
    end

    let(:rows) { Nokogiri::HTML(response.body).css('#visit-blocks tbody tr') }

    def cells(row)
      row.css('td').first(3).map { |cell| cell.text.squish }
    end

    before { get :show, params: { id: location.id } }

    it 'lists the blocks in position order with their applies-to' do
      expect(rows.map { |row| cells(row) }).to eq(
        [
          ['1', 'Parking help', 'All venues'],
          ['2', 'Seating rules (built in)', 'All venues'],
          ['3', 'Bar menu', 'Stage Two, Studio One']
        ]
      )
    end

    it 'renders no status column' do
      headers = Nokogiri::HTML(response.body).css('#visit-blocks thead th').map { |th| th.text.squish }

      expect(headers).to eq(['#', 'Block', 'Applies to', 'Actions'])
      expect(rows.map { |row| row.text.squish }).to all(satisfy { |text| !text.match?(/\b(In)?active\b/i) })
    end

    it 'follows the position order after a reorder' do
      third_block.move_up!
      third_block.move_up!
      get :show, params: { id: location.id }

      expect(rows.map { |row| cells(row)[1] }).to eq(['Bar menu', 'Parking help', 'Seating rules (built in)'])
    end

    it 'offers no move up on the first row and no move down on the last row' do
      labels = rows.map { |row| row.css('[title^="Move"]').map { |el| el['title'] } }

      expect(labels).to eq([['Move down'], ['Move up', 'Move down'], ['Move up']])
    end

    it 'points the move buttons at the right blocks' do
      body = response.body

      expect(body).to include(move_down_admin_location_visit_block_path(location, first_block))
      expect(body).not_to include(move_up_admin_location_visit_block_path(location, first_block))
      expect(body).to include(move_up_admin_location_visit_block_path(location, third_block))
      expect(body).not_to include(move_down_admin_location_visit_block_path(location, third_block))
    end

    it 'offers Edit, a confirmed Delete and Add block' do
      expect(response.body).to include(edit_admin_location_visit_block_path(location, second_block))
      delete_link = rows.first.at_css('a[data-method="delete"]')
      expect(delete_link['href']).to eq(admin_location_visit_block_path(location, first_block))
      expect(delete_link.attributes.keys.grep(/\Adata-confirm/)).not_to be_empty
      expect(response.body).to include(new_admin_location_visit_block_path(location))
    end
  end

  describe 'the show page with no blocks' do
    before { allow(controller).to receive(:current_user).and_return(admin_user) }

    it 'says no visit information has been set up' do
      get :show, params: { id: location.id }

      expect(response.body).to include('No visit information has been set up for this location yet.')
    end
  end

  describe 'as a theater user' do
    before { allow(controller).to receive(:current_user).and_return(theater_user) }

    it 'denies the index' do
      get :index
      expect(response).to redirect_to(root_path)
    end

    it 'denies showing a location' do
      get :show, params: { id: location.id }
      expect(response).to redirect_to(root_path)
    end

    it 'denies the new form' do
      get :new
      expect(response).to redirect_to(root_path)
    end

    it 'denies the edit form' do
      get :edit, params: { id: location.id }
      expect(response).to redirect_to(root_path)
    end

    it 'denies creating a location' do
      expect { post :create, params: valid_params }.not_to change(Location, :count)
      expect(response).to redirect_to(root_path)
    end

    it 'denies updating a location' do
      patch :update, params: { id: location.id, location: { name: 'Hijacked' } }

      expect(response).to redirect_to(root_path)
      expect(location.reload.name).to eq('Main Building')
    end
  end

  it 'offers no route to destroy a location' do
    expect do
      Rails.application.routes.recognize_path("/admin/locations/#{location.id}", method: :delete)
    end.to raise_error(ActionController::RoutingError)
  end
end
