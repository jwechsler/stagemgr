require 'rails_helper'

RSpec.describe Admin::ProductionsController, type: :controller do
  render_views

  # Explicit names: the factory sequence ("Theater #n") can collide with the
  # production-name sequence ("Production #m") under datatable global search,
  # which tokenizes the term — searching "Theater #8" matches "Production #89".
  let(:theater)       { FactoryBot.create(:theater, name: 'Alpha Stage') }
  let(:other_theater) { FactoryBot.create(:theater, name: 'Zenith Playhouse') }
  let!(:production)       { FactoryBot.create(:production, theater: theater) }
  let!(:other_production) { FactoryBot.create(:production, theater: other_theater) }

  let(:admin_user)   { FactoryBot.create(:admin_user) }
  let(:theater_user) { FactoryBot.create(:user, theaters: [theater]) }

  def datatable_params(search: '')
    columns = %w[name theater season status actions].each_with_index.to_h do |col, i|
      [i.to_s, { data: col, searchable: 'true', orderable: 'false',
                 search: { value: '', regex: 'false' } }]
    end
    { draw: '1', start: '0', length: '25',
      search: { value: search, regex: 'false' }, columns: columns }
  end

  describe 'GET #index (global)' do
    context 'as an admin' do
      before { allow(controller).to receive(:current_user).and_return(admin_user) }

      it 'renders the global index page' do
        get :index
        expect(response).to have_http_status(:ok)
        expect(response.body).to include('global-production-listing')
      end

      it 'returns productions across all theaters as JSON with a theater column' do
        get :index, params: datatable_params, format: :json
        payload = response.parsed_body
        names = payload['data'].pluck('name').join
        expect(names).to include(production.name)
        expect(names).to include(other_production.name)
        expect(payload['data'].first).to have_key('theater')
      end

      it 'filters by theater name through the global search' do
        get :index, params: datatable_params(search: other_theater.name), format: :json
        payload = response.parsed_body
        names = payload['data'].pluck('name').join
        expect(names).to include(other_production.name)
        expect(names).not_to include(production.name)
      end
    end

    context 'as a theater user' do
      before { allow(controller).to receive(:current_user).and_return(theater_user) }

      it 'only returns productions for granted theaters' do
        get :index, params: datatable_params, format: :json
        payload = response.parsed_body
        names = payload['data'].pluck('name').join
        expect(names).to include(production.name)
        expect(names).not_to include(other_production.name)
      end
    end
  end

  describe 'GET #search' do
    before { allow(controller).to receive(:current_user).and_return(admin_user) }

    it 'returns matching productions for a whitelisted scope' do
      get :search, params: { q: production.name, scope: 'reports' }, format: :json
      labels = response.parsed_body.pluck('label').join
      expect(labels).to include(production.name)
    end

    it 'omits group entries when groups=0' do
      get :search, params: { q: theater.name, scope: 'reports', groups: '0' }, format: :json
      expect(response.parsed_body.none? { |r| r['group_key'] }).to be(true)
    end

    it 'rejects an unknown scope with 400' do
      get :search, params: { q: 'x', scope: 'evil' }, format: :json
      expect(response).to have_http_status(:bad_request)
    end
  end

  describe 'GET #resolve_group' do
    before { allow(controller).to receive(:current_user).and_return(admin_user) }

    it 'expands a theater group into productions' do
      get :resolve_group, params: { group_key: "theater:#{theater.id}", scope: 'reports' },
                          format: :json
      names = response.parsed_body.pluck('name')
      expect(names).to include(production.name)
      expect(names).not_to include(other_production.name)
    end

    it 'rejects an unknown scope with 400' do
      get :resolve_group, params: { group_key: 'season:2025', scope: 'evil' }, format: :json
      expect(response).to have_http_status(:bad_request)
    end
  end

  describe 'GET #index (nested under theater)' do
    before { allow(controller).to receive(:current_user).and_return(admin_user) }

    it 'still returns the per-theater datatable JSON' do
      params = datatable_params.merge(theater_id: theater.id)
      params[:columns] = params[:columns].reject { |_, c| c[:data] == 'theater' }
      get :index, params: params, format: :json
      payload = response.parsed_body
      names = payload['data'].pluck('name').join
      expect(names).to include(production.name)
      expect(names).not_to include(other_production.name)
    end

    it 'redirects HTML requests to the theater page' do
      get :index, params: { theater_id: theater.id }
      expect(response).to redirect_to(admin_theater_path(theater))
    end
  end
  describe 'GET #show' do
    before { allow(controller).to receive(:current_user).and_return(admin_user) }

    it 'composes the email attendees message in the markdown editor, previewed as email' do
      get :show, params: { theater_id: theater.id, id: production.id }

      html = Nokogiri::HTML(response.body)
      editor = html.at_css('#email-attendees-modal .markdown-editor[data-markdown-flavor="email"]')
      expect(editor).to be_present
      expect(editor.at_css('textarea#broadcast-body[name="body"][required]')).to be_present
      expect(editor.at_css('.markdown-editor__edit')['hidden']).to be_nil
    end

    # The URL names the production; the modal's form adds the performance it opens for.
    it 'offers a sample of the attendee email inside the modal form' do
      get :show, params: { theater_id: theater.id, id: production.id }

      sample = Nokogiri::HTML(response.body).at_css('#email-attendees-form .markdown-editor__sample')
      expect(sample['data-url']).to end_with("/admin/sample_emails?kind=performance_broadcast&production_id=#{production.id}")
    end
  end

  describe 'GET #edit' do
    before { allow(controller).to receive(:current_user).and_return(admin_user) }

    it 'offers samples in the headers of the confirmation and follow-up message editors' do
      get :edit, params: { theater_id: theater.id, id: production.id }

      html = Nokogiri::HTML(response.body)
      urls = html.css('.markdown-editor__header .markdown-editor__sample').pluck('data-url')
      expect(urls).to contain_exactly(
        "/admin/sample_emails?kind=production_followup&production_id=#{production.id}",
        "/admin/sample_emails?kind=production_confirmation&production_id=#{production.id}"
      )
      expect(html.text).not_to include('Send sample follow-up email')
    end
  end

  describe 'PATCH #update returning to the page the edit came from' do
    before { allow(controller).to receive(:current_user).and_return(admin_user) }

    let(:params) { { theater_id: theater.id, id: production.id, production: { name: 'Renamed Production' } } }

    it 'returns to the page carried in return_to, such as the global productions list' do
      patch :update, params: params.merge(return_to: '/admin/productions')
      expect(response).to redirect_to('/admin/productions')
    end

    it 'returns to the production page when no return_to is given' do
      patch :update, params: params
      expect(response).to redirect_to(admin_theater_production_path(theater, production))
    end

    it 'ignores an off-site return_to rather than redirecting to it' do
      patch :update, params: params.merge(return_to: 'https://evil.example.com')
      expect(response).to redirect_to(admin_theater_production_path(theater, production))
    end

    it 'ignores a protocol-relative return_to rather than redirecting off-site' do
      patch :update, params: params.merge(return_to: '//evil.example.com/x')
      expect(response).to redirect_to(admin_theater_production_path(theater, production))
    end

    it 'carries the referring theater page into the edit form as return_to' do
      request.env['HTTP_REFERER'] = "http://test.host/admin/theaters/#{theater.id}"
      get :edit, params: { theater_id: theater.id, id: production.id }

      expect(response.body).to include('name="return_to"').and include(%(value="/admin/theaters/#{theater.id}"))
    end
  end

  describe 'PATCH #update capacity' do
    before do
      allow(controller).to receive(:current_user).and_return(admin_user)
      performance = FactoryBot.create(:performance, production: production)
      FactoryBot.create(:ticket_order, :for_a_pair_of_tickets, :paid_with_cash, performance: performance)
    end

    it 'refuses a general admission capacity below the seats already sold and says why' do
      patch :update, params: { theater_id: theater.id, id: production.id, production: { capacity: 1 } }

      expect(response).to have_http_status(:ok) # re-rendered edit
      expect(response.body).to include('seats sold or held')
      expect(production.reload.read_attribute(:capacity)).to eq(100)
    end
  end

  describe 'sales recorded externally' do
    before { allow(controller).to receive(:current_user).and_return(admin_user) }

    it 'updates sales_recorded_externally' do
      patch :update, params: { theater_id: theater.id, id: production.id,
                               production: { sales_recorded_externally: '1' } }

      expect(production.reload.sales_recorded_externally).to be true
    end

    it 'shows an External sales label on the show page when set' do
      production.update!(sales_recorded_externally: true)

      get :show, params: { theater_id: theater.id, id: production.id }

      expect(response.body).to include('External sales')
    end

    it 'omits the External sales label when sales are recorded in house' do
      get :show, params: { theater_id: theater.id, id: production.id }

      expect(response.body).not_to include('External sales')
    end
  end

  describe 'DELETE #destroy' do
    before { allow(controller).to receive(:current_user).and_return(admin_user) }

    it 'redirects back with the errors when a production with ticket orders cannot be destroyed' do
      order = FactoryBot.create(:ticket_order, :for_a_pair_of_tickets, :paid_with_cash)
      sold = order.performance.production

      delete :destroy, params: { theater_id: sold.theater_id, id: sold.id }

      expect(response).to redirect_to(admin_theater_production_path(sold.theater, sold))
      expect(flash[:error]).to be_present
      expect(Production.exists?(sold.id)).to be true
    end
  end
end
