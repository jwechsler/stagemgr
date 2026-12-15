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

      it 'moves home to a new location created with home ticked' do
        post :create, params: { location: valid_params[:location].merge(home: '1') }

        created = Location.find_by!(name: 'Annex')
        expect(response).to redirect_to(admin_location_path(created))
        expect(flash[:notice]).to eq(
          'Location was successfully created. Home location moved from Main Building to Annex.'
        )
        expect(Location.home).to eq(created)
        expect(location.reload.home).to be false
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

      it 'gives the plain notice when an ordinary field changes' do
        patch :update, params: { id: location.id, location: { name: 'Renamed Building' } }

        expect(flash[:notice]).to eq('Location was successfully updated.')
        expect(location.reload.home).to be true
      end

      it 'moves home to a second location ticked home and names both in the notice' do
        annex = FactoryBot.create(:location, name: 'Annex')
        patch :update, params: { id: annex.id, location: { home: '1' } }

        expect(response).to redirect_to(admin_location_path(annex))
        expect(flash[:notice]).to eq(
          'Location was successfully updated. Home location moved from Main Building to Annex.'
        )
        expect(annex.reload.home).to be true
        expect(location.reload.home).to be false
        expect(Location.where(home: true).count).to eq(1)
      end

      it 're-renders the form and keeps home when home is unticked on the home location' do
        patch :update, params: { id: location.id, location: { home: '0' } }

        expect(response).to render_template(:edit)
        expect(response.body).to include('tick it on the location that should be home instead')
        expect(location.reload.home).to be true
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

  describe 'the show page block list with a digital ticket block' do
    before { allow(controller).to receive(:current_user).and_return(box_office_user) }

    let!(:digital_block) { FactoryBot.create(:visit_block, :digital_ticket, location: location, title: 'Your ticket') }
    let!(:text_block) { FactoryBot.create(:visit_block, location: location, title: 'Parking help') }
    let!(:bar_block) { FactoryBot.create(:visit_block, location: location, title: 'Bar menu') }
    let(:rows) { Nokogiri::HTML(response.body).css('#visit-blocks tbody tr') }

    before { get :show, params: { id: location.id } }

    it 'lists the digital block first, unnumbered and marked, before the numbered text blocks' do
      cells = rows.map { |row| row.css('td').first(2).map { |cell| cell.text.squish } }

      expect(cells).to eq([['', 'Your ticket (Digital ticket)'], ['1', 'Parking help'], ['2', 'Bar menu']])
    end

    it 'gives the digital block a note and no move buttons, and the text blocks their arrows' do
      digital_row = rows.first

      expect(digital_row.text.squish).to include('Shown at the top of digital-ticket emails')
      expect(digital_row.css('[title^="Move"]')).to be_empty
      expect(rows.to_a.last(2).map { |row| row.css('[title^="Move"]').map { |el| el['title'] } })
        .to eq([['Move down'], ['Move up']])
    end
  end

  describe 'the show page block list with digital and non-digital ticket blocks' do
    before { allow(controller).to receive(:current_user).and_return(box_office_user) }

    let!(:text_block) { FactoryBot.create(:visit_block, location: location, title: 'Parking help') }
    let!(:digital_block) { FactoryBot.create(:visit_block, :digital_ticket, location: location, title: 'Your ticket') }
    let!(:pickup_block) { FactoryBot.create(:visit_block, :non_digital_ticket, location: location, title: 'Pickup') }
    let!(:bar_block) { FactoryBot.create(:visit_block, location: location, title: 'Bar menu') }
    let(:rows) { Nokogiri::HTML(response.body).css('#visit-blocks tbody tr') }

    before { get :show, params: { id: location.id } }

    it 'lists both ticket delivery blocks first, unnumbered and marked, before the numbered text blocks' do
      cells = rows.map { |row| row.css('td').first(2).map { |cell| cell.text.squish } }

      expect(cells).to eq([['', 'Your ticket (Digital ticket)'], ['', 'Pickup (Non-digital ticket)'],
                           ['1', 'Parking help'], ['2', 'Bar menu']])
    end

    it 'hides move up on the first ordered row and move down on the last, though delivery rows precede' do
      labels = rows.map { |row| row.css('[title^="Move"]').map { |el| el['title'] } }

      expect(labels).to eq([[], [], ['Move down'], ['Move up']])
    end

    it 'gives the non-digital block its own note and no move buttons' do
      pickup_row = rows[1]

      expect(pickup_row.text.squish).to include('Shown at the top of non-digital-ticket emails')
      expect(pickup_row.text.squish).not_to include('Shown at the top of digital-ticket emails')
      expect(pickup_row.css('[title^="Move"]')).to be_empty
      expect(rows.to_a.last(2).map { |row| row.css('[title^="Move"]').map { |el| el['title'] } })
        .to eq([['Move down'], ['Move up']])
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

  describe 'GET #email_preview' do
    # Theater.default_theater supplies the sample order's house; the sample
    # order is paid with CashPaymentType.first.
    let!(:house) { FactoryBot.create(:theater, name: 'House Theater') }
    let!(:stage) { FactoryBot.create(:venue, name: 'Stage Two', location: location) }
    let!(:block) do
      FactoryBot.create(:visit_block, location: location, title: 'Parking help', body: 'Park in the **north** lot.')
    end
    let(:csp) { response.headers['Content-Security-Policy'] }

    before { FactoryBot.create(:cash_payment_type) }

    shared_examples 'an email previewer' do
      %w[confirmation reminder].each do |kind|
        it "renders the #{kind} email as sandboxed HTML" do
          get :email_preview, params: { id: location.id, kind: kind, venue_id: stage.id }

          expect(response).to have_http_status(:ok)
          expect(response.media_type).to eq('text/html')
          expect(csp).to start_with('sandbox;')
          expect(csp).to eq(Admin::LocationsController::EMAIL_PREVIEW_CSP)
          expect(response.body).to include('About your visit to Main Building', 'Park in the <strong>north</strong> lot.')
        end
      end

      it 'uses the first venue by name without a venue id' do
        get :email_preview, params: { id: location.id, kind: 'confirmation' }

        expect(response).to have_http_status(:ok)
        expect(response.body).to include('About your visit to Main Building')
      end
    end

    describe 'as an admin' do
      before { allow(controller).to receive(:current_user).and_return(admin_user) }

      it_behaves_like 'an email previewer'
    end

    describe 'as a box office user' do
      before { allow(controller).to receive(:current_user).and_return(box_office_user) }

      it_behaves_like 'an email previewer'

      it 'answers an unknown kind with 400, a plain message and the CSP header' do
        get :email_preview, params: { id: location.id, kind: 'followup' }

        expect(response).to have_http_status(:bad_request)
        expect(response.media_type).to eq('text/plain')
        expect(response.body).to eq('Choose a confirmation or reminder preview.')
        expect(csp).to start_with('sandbox;')
      end

      it 'answers a missing kind with 400' do
        get :email_preview, params: { id: location.id }

        expect(response).to have_http_status(:bad_request)
        expect(csp).to start_with('sandbox;')
      end

      it 'answers a location with no venues with 422, a plain message and the CSP header' do
        bare = FactoryBot.create(:location, name: 'Bare Hall')
        get :email_preview, params: { id: bare.id, kind: 'confirmation' }

        expect(response).to have_http_status(:unprocessable_entity)
        expect(response.media_type).to eq('text/plain')
        expect(response.body).to eq('Add a venue to this location first, so the sample has somewhere to be.')
        expect(csp).to start_with('sandbox;')
      end

      it 'answers a missing default theater with 422' do
        allow(Theater).to receive(:default_theater).and_return(nil)
        get :email_preview, params: { id: location.id, kind: 'confirmation' }

        expect(response).to have_http_status(:unprocessable_entity)
        expect(response.body).to eq('No default theater is set up, so there is nowhere to build the sample.')
        expect(csp).to start_with('sandbox;')
      end

      it 'answers a venue of another location with 404, a plain message and the CSP header' do
        foreign = FactoryBot.create(:venue, location: FactoryBot.create(:location, name: 'Elsewhere'))
        get :email_preview, params: { id: location.id, kind: 'confirmation', venue_id: foreign.id }

        expect(response).to have_http_status(:not_found)
        expect(response.media_type).to eq('text/plain')
        expect(response.body).to eq('That venue is not at this location.')
        expect(csp).to start_with('sandbox;')
      end

      describe 'a digital ticket preview' do
        let!(:studio) { FactoryBot.create(:venue, name: 'Studio One', location: location) }
        let!(:digital_block) do
          FactoryBot.create(:visit_block, :digital_ticket, location: location, venues: [stage],
                                                           title: 'Your Ticket at the Door')
        end
        let(:page) { Nokogiri::HTML(response.body) }

        it 'renders the digital block with the QR code inline as a data URI' do
          get :email_preview, params: { id: location.id, kind: 'confirmation', venue_id: stage.id, digital: '1' }

          expect(response).to have_http_status(:ok)
          expect(response.media_type).to eq('text/html')
          expect(response.body).to include('Your Ticket at the Door')
          expect(page.css('img').pluck('src')).to include(a_string_starting_with('data:image/jpeg;base64,'))
          expect(response.body).not_to include('cid:')
        end

        it 'answers a venue without a digital ticket block with 422 and the reason' do
          get :email_preview, params: { id: location.id, kind: 'confirmation', venue_id: studio.id, digital: '1' }

          expect(response).to have_http_status(:unprocessable_entity)
          expect(response.body).to include('does not offer digital tickets')
          expect(csp).to start_with('sandbox;')
        end

        it 'answers a digital value other than 0 or 1 with 400' do
          get :email_preview, params: { id: location.id, kind: 'confirmation', venue_id: stage.id, digital: 'maybe' }

          expect(response).to have_http_status(:bad_request)
          expect(csp).to start_with('sandbox;')
        end

        it 'previews a pickup order without the digital param' do
          get :email_preview, params: { id: location.id, kind: 'confirmation', venue_id: stage.id }

          expect(response).to have_http_status(:ok)
          expect(page.text.squish).to include('will be waiting at the')
          expect(response.body).not_to include('Your Ticket at the Door', 'data:image/jpeg')
        end
      end
    end

    it 'denies a theater user' do
      allow(controller).to receive(:current_user).and_return(theater_user)
      get :email_preview, params: { id: location.id, kind: 'confirmation' }

      expect(response).to redirect_to(root_path)
    end

    it 'sends a user who is not logged in to the login page' do
      allow(controller).to receive(:current_user).and_return(nil)
      get :email_preview, params: { id: location.id, kind: 'confirmation' }

      expect(response).to redirect_to(login_path)
    end
  end

  describe 'the show page email preview section' do
    before { allow(controller).to receive(:current_user).and_return(box_office_user) }

    let(:page) { Nokogiri::HTML(response.body) }
    let(:links) { page.css('a[data-email-preview-link]') }

    context 'with one venue' do
      let!(:stage) { FactoryBot.create(:venue, name: 'Stage Two', location: location) }

      before { get :show, params: { id: location.id } }

      it 'links both previews to the venue in a new window' do
        expect(links.map { |link| link.text.squish }).to eq(['Preview confirmation', 'Preview reminder'])
        expect(links.pluck('href')).to eq(
          [email_preview_admin_location_path(location, kind: 'confirmation', venue_id: stage.id),
           email_preview_admin_location_path(location, kind: 'reminder', venue_id: stage.id)]
        )
        expect(links.pluck('target')).to all(eq('_blank'))
      end

      it 'offers no venue select' do
        expect(page.css('select#email-preview-venue')).to be_empty
      end
    end

    context 'with more than one venue' do
      let!(:studio) { FactoryBot.create(:venue, name: 'Studio One', location: location) }
      let!(:stage) { FactoryBot.create(:venue, name: 'Stage Two', location: location) }

      before { get :show, params: { id: location.id } }

      it 'offers the venues by name, the first selected, and links to the first' do
        options = page.css('select#email-preview-venue option')

        expect(options.map(&:text)).to eq(['Stage Two', 'Studio One'])
        expect(options.find { |option| option['selected'] }['value']).to eq(stage.id.to_s)
        expect(links.pluck('href')).to eq(
          [email_preview_admin_location_path(location, kind: 'confirmation', venue_id: stage.id),
           email_preview_admin_location_path(location, kind: 'reminder', venue_id: stage.id)]
        )
      end
    end

    context 'with a venue that offers digital tickets' do
      let!(:stage) { FactoryBot.create(:venue, name: 'Stage Two', location: location) }
      let!(:studio) { FactoryBot.create(:venue, name: 'Studio One', location: location) }
      let(:digital_links) { page.css('a[data-email-preview-digital]') }

      it 'offers the digital previews, flags each venue option, and shows them for a digital first venue' do
        FactoryBot.create(:visit_block, :digital_ticket, location: location, venues: [stage])
        get :show, params: { id: location.id }

        options = page.css('select#email-preview-venue option')
        expect(options.to_h { |option| [option.text, option['data-digital-tickets']] })
          .to eq('Stage Two' => 'true', 'Studio One' => 'false')
        expect(digital_links.map { |link| link.text.squish })
          .to eq(['Preview digital confirmation', 'Preview digital reminder'])
        expect(digital_links.pluck('href')).to eq(
          [email_preview_admin_location_path(location, kind: 'confirmation', venue_id: stage.id, digital: 1),
           email_preview_admin_location_path(location, kind: 'reminder', venue_id: stage.id, digital: 1)]
        )
        expect(digital_links.map { |link| link['class'].split }).to all(satisfy { |classes| classes.exclude?('hide') })
      end

      it 'hides the digital previews when the first venue does not offer digital tickets' do
        FactoryBot.create(:visit_block, :digital_ticket, location: location, venues: [studio])
        get :show, params: { id: location.id }

        expect(digital_links.size).to eq(2)
        expect(digital_links.map { |link| link['class'].split }).to all(include('hide'))
      end

      it 'renders no digital previews when no venue offers digital tickets' do
        get :show, params: { id: location.id }

        expect(links.size).to eq(2)
        expect(digital_links).to be_empty
      end
    end

    context 'with no venues' do
      before { get :show, params: { id: location.id } }

      it 'renders no preview section' do
        expect(response).to have_http_status(:ok)
        expect(response.body).not_to include('Email preview', 'Preview confirmation')
        expect(page.css('[data-email-preview]')).to be_empty
      end
    end
  end

  it 'offers no route to destroy a location' do
    expect do
      Rails.application.routes.recognize_path("/admin/locations/#{location.id}", method: :delete)
    end.to raise_error(ActionController::RoutingError)
  end

  describe 'the ticket printer setting' do
    let(:printer_select) { Nokogiri::HTML(response.body).at_css('select#location_ticket_printer') }

    before { allow(controller).to receive(:current_user).and_return(admin_user) }

    context 'with named printers' do
      before do
        Rails.configuration.x.tktprint = {
          'service' => 'http://user:secret@tktprint.test:3000',
          'printers' => { 'main_box_office' => { 'label' => 'Main Box Office' },
                          'second_counter' => { 'label' => 'Second Counter', 'service' => 'https://c:pw@second.test' } }
        }
      end

      it 'saves a named printer' do
        patch :update, params: { id: location.id, location: { ticket_printer: 'second_counter' } }

        expect(response).to redirect_to(admin_location_path(location))
        expect(location.reload.ticket_printer).to eq('second_counter')
      end

      it 'stores nil when the default printer (blank) is chosen' do
        location.update!(ticket_printer: 'main_box_office')
        patch :update, params: { id: location.id, location: { ticket_printer: '' } }

        expect(response).to redirect_to(admin_location_path(location))
        expect(location.reload.ticket_printer).to be_nil
      end

      it 'accepts and keeps a handle this environment does not define' do
        patch :update, params: { id: location.id, location: { ticket_printer: 'lobby_kiosk' } }

        expect(response).to redirect_to(admin_location_path(location))
        expect(location.reload.ticket_printer).to eq('lobby_kiosk')
      end

      it 'offers the printers on the edit page with a stored undefined handle selected' do
        location.update!(ticket_printer: 'lobby_kiosk')
        get :edit, params: { id: location.id }

        options = printer_select.css('option')
        expect(options.map { |option| [option.text, option['value']] }).to eq(
          [['Default printer', ''], ['Main Box Office', 'main_box_office'], ['Second Counter', 'second_counter'],
           ['lobby_kiosk (not configured here — prints to the default)', 'lobby_kiosk']]
        )
        expect(options.select { |option| option['selected'] }.pluck('value')).to eq(['lobby_kiosk'])
      end

      it 'shows the printer label on the show page' do
        location.update!(ticket_printer: 'second_counter')
        get :show, params: { id: location.id }

        expect(Nokogiri::HTML(response.body).text.squish).to include('Ticket printer: Second Counter')
      end
    end

    context 'with no named printers and no stored handle' do
      before { Rails.configuration.x.tktprint = { 'service' => 'http://user:secret@tktprint.test:3000' } }

      it 'shows no Ticket printer input on the edit page' do
        get :edit, params: { id: location.id }

        expect(response).to have_http_status(:ok)
        expect(printer_select).to be_nil
        expect(response.body).not_to include('Ticket printer')
      end
    end
  end

  describe 'a location whose stored name opens with a lower-case article' do
    before do
      location.update!(name: 'the Annex')
      allow(controller).to receive(:current_user).and_return(admin_user)
    end

    it 'capitalises the article in the index table' do
      get :index

      expect(response.body).to include('>The Annex<')
      expect(response.body).not_to include('>the Annex<')
    end

    it 'capitalises the article in the show heading' do
      get :show, params: { id: location.id }

      expect(response.body).to include('<h2>The Annex</h2>')
    end
  end
end
