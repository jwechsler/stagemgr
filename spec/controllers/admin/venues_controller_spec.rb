require 'rails_helper'
require Rails.root.join('spec/support/shared_examples/datatable_row_id')

RSpec.describe Admin::VenuesController, type: :controller do
  render_views

  let(:admin_user)      { FactoryBot.create(:admin_user) }
  let(:box_office_user) { FactoryBot.create(:user, is_box_office_user: true) }

  let!(:location) { FactoryBot.create(:location, name: 'Main Building', home: true, pickup_point: 'box office') }
  let!(:stage) { FactoryBot.create(:venue, name: 'Stage Two', location: location) }
  let!(:studio) { FactoryBot.create(:venue, name: 'Studio One', location: location) }

  before { allow(controller).to receive(:current_user).and_return(box_office_user) }

  describe 'GET #show' do
    let(:listed_titles) { Nokogiri::HTML(response.body).css('ol#venue-visit-blocks li').map { |li| li.text.squish } }

    it 'links to the venue location' do
      get :show, params: { id: stage.id }

      expect(Nokogiri::HTML(response.body).at_css("a[href='#{admin_location_path(location)}']").text)
        .to eq('Main Building')
    end

    it 'lists only the blocks that apply to the venue, in position order' do
      FactoryBot.create(:visit_block, location: location, title: 'Studio bar', venues: [studio])
      FactoryBot.create(:visit_block, location: location, title: 'Parking help')
      FactoryBot.create(:visit_block, location: location, title: 'Stage elevator', venues: [stage])
      FactoryBot.create(:visit_block, :seating_policy, location: location, title: 'Seating rules')
      FactoryBot.create(:visit_block, location: FactoryBot.create(:location), title: 'Annex parking')

      get :show, params: { id: stage.id }

      expect(listed_titles).to eq(['Parking help', 'Stage elevator', 'Seating rules'])
    end

    it 'follows the location order after a block is moved' do
      FactoryBot.create(:visit_block, location: location, title: 'Parking help')
      FactoryBot.create(:visit_block, location: location, title: 'Bar menu').move_up!

      get :show, params: { id: stage.id }

      expect(listed_titles).to eq(['Bar menu', 'Parking help'])
    end

    it 'shows the empty-state sentence when no block applies' do
      FactoryBot.create(:visit_block, location: location, title: 'Studio bar', venues: [studio])

      get :show, params: { id: stage.id }

      expect(response.body).to include('No visit information applies to this venue yet.')
      expect(response.body).not_to include('venue-visit-blocks')
    end

    describe 'the digital tickets line' do
      let(:line) { Nokogiri::HTML(response.body).at_css('#venue-digital-tickets') }

      it 'says offered and links to the digital block that applies' do
        digital = FactoryBot.create(:visit_block, :digital_ticket, location: location, title: 'Your ticket',
                                                                   venues: [stage])

        get :show, params: { id: stage.id }

        expect(line.text.squish).to include('Digital tickets: offered')
        link = line.at_css('a')
        expect(link['href']).to eq(edit_admin_location_visit_block_path(location, digital))
        expect(link.text).to eq('Your ticket')
      end

      it 'says not offered when no digital block applies to the venue' do
        FactoryBot.create(:visit_block, :digital_ticket, location: location, venues: [studio])

        get :show, params: { id: stage.id }

        expect(line.text.squish).to include('Digital tickets: not offered')
        expect(line.at_css('a')).to be_nil
      end

      it 'says not offered when only a non-digital block applies to the venue' do
        FactoryBot.create(:visit_block, :non_digital_ticket, location: location, venues: [stage])

        get :show, params: { id: stage.id }

        expect(line.text.squish).to include('Digital tickets: not offered')
        expect(line.at_css('a')).to be_nil
      end
    end

    it 'lists ticket delivery blocks first and marks each in the venue list with the orders it is shown with' do
      FactoryBot.create(:visit_block, location: location, title: 'Parking help')
      FactoryBot.create(:visit_block, :digital_ticket, location: location, title: 'Your ticket')
      FactoryBot.create(:visit_block, :non_digital_ticket, location: location, title: 'Pickup')

      get :show, params: { id: stage.id }

      expect(listed_titles).to eq(['Your ticket (Digital ticket: shown only with digital-ticket orders)',
                                   'Pickup (Non-digital ticket: shown only with box office pickup orders)',
                                   'Parking help'])
    end
  end

  describe 'DELETE #destroy' do
    # Ability grants no role :destroy on Venue, so the spec grants it to reach the action.
    before do
      ability = Ability.new(box_office_user).tap { |granted| granted.can :destroy, Venue }
      allow(controller).to receive(:current_ability).and_return(ability)
    end

    it 'refuses to destroy a venue named by a visit block and names the block in the alert' do
      FactoryBot.create(:visit_block, location: location, title: 'Stage elevator', venues: [stage])

      delete :destroy, params: { id: stage.id }

      expect(response).to redirect_to(admin_venues_url)
      expect(flash[:alert]).to include('Stage elevator')
      expect(Venue.exists?(stage.id)).to be true
    end

    it 'destroys a venue no visit block names' do
      FactoryBot.create(:visit_block, location: location, title: 'Parking help')

      delete :destroy, params: { id: studio.id }

      expect(response).to redirect_to(admin_venues_url)
      expect(flash[:notice]).to eq('Successfully destroyed venue.')
      expect(Venue.exists?(studio.id)).to be false
    end
  end

  # Box office staff read venues; only admins configure them.
  describe 'as a box office user' do
    include DatatableRowIdParams

    it 'denies the new form' do
      get :new
      expect(response).to redirect_to(root_path)
    end

    it 'denies creating a venue' do
      expect { post :create, params: { venue: { name: 'Sneaky Stage', location_id: location.id } } }
        .not_to change(Venue, :count)
      expect(response).to redirect_to(root_path)
    end

    it 'denies the edit form' do
      get :edit, params: { id: stage.id }
      expect(response).to redirect_to(root_path)
    end

    it 'denies updating a venue' do
      patch :update, params: { id: stage.id, venue: { name: 'Hijacked', ticket_printer: 'lobby_kiosk' } }

      expect(response).to redirect_to(root_path)
      expect(stage.reload.name).to eq('Stage Two')
      expect(stage.ticket_printer).to be_nil
    end

    it 'offers no Edit button in the datatable' do
      get :index, format: :json, params: datatable_row_id_params(%w[name location actions])

      row = response.parsed_body['data'].find { |data| data['name'].include?('Stage Two') }
      expect(row['actions']).not_to include(edit_admin_venue_path(stage))
    end
  end

  describe 'as an admin' do
    include DatatableRowIdParams

    before { allow(controller).to receive(:current_user).and_return(admin_user) }

    it 'offers an Edit button in the datatable' do
      get :index, format: :json, params: datatable_row_id_params(%w[name location actions])

      row = response.parsed_body['data'].find { |data| data['name'].include?('Stage Two') }
      expect(row['actions']).to include(edit_admin_venue_path(stage))
    end

    it 'renders the edit form' do
      get :edit, params: { id: stage.id }

      expect(response).to have_http_status(:ok)
      expect(response.body).to include('Stage Two')
    end
  end

  describe 'PATCH #update' do
    # Configuring a venue is for admins only.
    before { allow(controller).to receive(:current_user).and_return(admin_user) }

    it 're-renders the form and keeps the location of a venue named by a visit block' do
      FactoryBot.create(:visit_block, location: location, title: 'Stage elevator', venues: [stage])
      annex = FactoryBot.create(:location, name: 'Annex')

      patch :update, params: { id: stage.id, venue: { location_id: annex.id } }

      expect(response).to have_http_status(:ok)
      expect(response).to render_template(:edit)
      expect(response.body).to include('Stage elevator')
      expect(stage.reload.location).to eq(location)
    end

    describe 'the ticket printer' do
      before do
        Rails.configuration.x.tktprint = {
          'service' => 'http://user:secret@tktprint.test:3000',
          'printers' => { 'main_box_office' => { 'label' => 'Main Box Office' },
                          'second_counter' => { 'label' => 'Second Counter', 'service' => 'https://c:pw@second.test' } }
        }
      end

      it 'saves a named printer' do
        patch :update, params: { id: stage.id, venue: { ticket_printer: 'second_counter' } }

        expect(response).to redirect_to(admin_venue_path(stage))
        expect(stage.reload.ticket_printer).to eq('second_counter')
      end

      it 'stores nil when the default printer (blank) is chosen' do
        stage.update!(ticket_printer: 'main_box_office')

        patch :update, params: { id: stage.id, venue: { ticket_printer: '' } }

        expect(response).to redirect_to(admin_venue_path(stage))
        expect(stage.reload.ticket_printer).to be_nil
      end

      it 'accepts and keeps a handle this environment does not define' do
        patch :update, params: { id: stage.id, venue: { ticket_printer: 'lobby_kiosk' } }

        expect(response).to redirect_to(admin_venue_path(stage))
        expect(stage.reload.ticket_printer).to eq('lobby_kiosk')
      end

      it 'changes only the venue updated, not the other venue in its location' do
        patch :update, params: { id: stage.id, venue: { ticket_printer: 'second_counter' } }

        expect(studio.reload.ticket_printer).to be_nil
      end

      it 'offers the default, each named printer and the CSV list on the edit page, with the stored one selected' do
        stage.update!(ticket_printer: 'second_counter')

        get :edit, params: { id: stage.id }

        options = Nokogiri::HTML(response.body).css('select#venue_ticket_printer option')
        expect(options.map(&:text)).to eq(['Default printer', 'Main Box Office', 'Second Counter', 'CSV list (no printing)'])
        expect(options.find { |option| option['selected'] }['value']).to eq('second_counter')
      end

      it 'keeps an undefined stored handle as an option on the edit page' do
        stage.update!(ticket_printer: 'lobby_kiosk')

        get :edit, params: { id: stage.id }

        selected = Nokogiri::HTML(response.body).at_css('select#venue_ticket_printer option[selected]')
        expect(selected['value']).to eq('lobby_kiosk')
        expect(selected.text).to include('not configured here')
      end

      it 'names the printer on the show page' do
        stage.update!(ticket_printer: 'main_box_office')

        get :show, params: { id: stage.id }

        expect(Nokogiri::HTML(response.body).at_css('#venue-ticket-printer').text.squish)
          .to eq('Ticket printer: Main Box Office')
      end

      it 'saves the CSV list' do
        patch :update, params: { id: stage.id, venue: { ticket_printer: 'csv_list' } }

        expect(response).to redirect_to(admin_venue_path(stage))
        expect(stage.reload.ticket_printer).to eq('csv_list')
      end

      it 'selects the CSV list on the edit page for a venue set to it' do
        stage.update!(ticket_printer: 'csv_list')

        get :edit, params: { id: stage.id }

        selected = Nokogiri::HTML(response.body).at_css('select#venue_ticket_printer option[selected]')
        expect(selected['value']).to eq('csv_list')
        expect(selected.text).to eq('CSV list (no printing)')
      end

      it 'names the CSV list on the show page' do
        stage.update!(ticket_printer: 'csv_list')

        get :show, params: { id: stage.id }

        expect(Nokogiri::HTML(response.body).at_css('#venue-ticket-printer').text.squish)
          .to eq('Ticket printer: CSV list (no printing)')
      end

      it 'offers the default printer and the CSV list when no printer is named and the venue stores none' do
        Rails.configuration.x.tktprint = { 'service' => 'http://user:secret@tktprint.test:3000' }

        get :edit, params: { id: stage.id }

        options = Nokogiri::HTML(response.body).css('select#venue_ticket_printer option')
        expect(options.map(&:text)).to eq(['Default printer', 'CSV list (no printing)'])
      end

      it 'shows the default printer on the show page when no printer is named and the venue stores none' do
        Rails.configuration.x.tktprint = { 'service' => 'http://user:secret@tktprint.test:3000' }

        get :show, params: { id: stage.id }

        expect(Nokogiri::HTML(response.body).at_css('#venue-ticket-printer').text.squish)
          .to eq('Ticket printer: Default printer')
      end

      it 'hints at what the CSV list means on the edit page' do
        get :edit, params: { id: stage.id }

        expect(response.body).to include('CSV list means nothing prints for this venue')
      end
    end
  end

  describe 'GET #index as datatable JSON' do
    include DatatableRowIdParams

    it 'includes each venue location as a link' do
      get :index, format: :json, params: datatable_row_id_params(%w[name location actions])

      expect(response).to have_http_status(:ok)
      row = response.parsed_body['data'].find { |data| data['name'].include?('Stage Two') }
      expect(row['location']).to include('Main Building')
      expect(row['location']).to include(admin_location_path(location))
    end

    it 'names each venue box office: its printer label, or the default printer' do
      Rails.configuration.x.tktprint = {
        'service' => 'http://user:secret@tktprint.test:3000',
        'printers' => { 'main_box_office' => { 'label' => 'Main Box Office' } }
      }
      stage.update!(ticket_printer: 'main_box_office')

      get :index, format: :json, params: datatable_row_id_params(%w[name location box_office actions])

      rows = response.parsed_body['data'].to_h { |data| [data['name'], data['box_office']] }
      expect(rows.find { |name, _| name.include?('Stage Two') }.last).to eq('Main Box Office')
      expect(rows.find { |name, _| name.include?('Studio One') }.last).to eq('Default printer')
    end

    it 'names a venue set to the CSV list by the CSV list label' do
      Rails.configuration.x.tktprint = { 'service' => 'http://user:secret@tktprint.test:3000' }
      stage.update!(ticket_printer: 'csv_list')

      get :index, format: :json, params: datatable_row_id_params(%w[name location box_office actions])

      row = response.parsed_body['data'].find { |data| data['name'].include?('Stage Two') }
      expect(row['box_office']).to eq('CSV list (no printing)')
    end

    it 'finds venues by their location name in the search box' do
      annex = FactoryBot.create(:location, name: 'Annex')
      FactoryBot.create(:venue, name: 'Annex Room', location: annex)
      # The actions column is left out of the request: VenueDatatable declares it
      # `serachable: false` (sic), so the gem treats it as searchable and any
      # search raises on its nil source. That is a separate, pre-existing bug.
      params = datatable_row_id_params(%w[name location])
      params[:search] = { value: 'Annex', regex: 'false' }

      get :index, format: :json, params: params

      expect(response).to have_http_status(:ok)
      expect(response.parsed_body['data'].pluck('name')).to contain_exactly(include('Annex Room'))
    end
  end
end
