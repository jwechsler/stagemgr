require 'rails_helper'
require Rails.root.join('spec/support/shared_examples/datatable_row_id')

RSpec.describe Admin::TheatersController, type: :controller do
  render_views

  let(:admin_user) { FactoryBot.create(:admin_user) }

  before do
    allow(controller).to receive(:current_user).and_return(admin_user)
  end

  def selected_status
    Nokogiri::HTML(response.body).at_css('select[name="theater[status]"] option[selected]')&.text
  end

  it 'shows an inactive theater as Inactive on its edit page' do
    theater = FactoryBot.create(:theater, name: 'Dark House', status: Theater::INACTIVE)

    get :edit, params: { id: theater.id }

    expect(selected_status).to eq(Theater::INACTIVE)
  end

  it 'carries the referring page into the edit form as return_to' do
    theater = FactoryBot.create(:theater, name: 'Linked House')

    request.env['HTTP_REFERER'] = 'http://test.host/admin/theaters'
    get :edit, params: { id: theater.id }

    expect(response.body).to include('name="return_to"').and include('value="/admin/theaters"')
  end

  it 'does not carry the edit page itself as return_to on a reload' do
    theater = FactoryBot.create(:theater, name: 'Reloaded House')

    request.env['HTTP_REFERER'] = "http://test.host/admin/theaters/#{theater.id}/edit"
    get :edit, params: { id: theater.id }

    expect(response.body).not_to include('name="return_to"')
  end

  it 'defaults a new theater to Active' do
    get :new

    expect(selected_status).to eq(Theater::ACTIVE)
  end

  describe 'DELETE #destroy' do
    it 'redirects back with the errors when a theater with productions cannot be destroyed' do
      theater = FactoryBot.create(:theater, name: 'Busy House')
      FactoryBot.create(:production, theater: theater)

      delete :destroy, params: { id: theater.id }

      expect(response).to redirect_to(admin_theater_path(theater))
      expect(flash[:error]).to be_present
      expect(Theater.exists?(theater.id)).to be true
    end
  end

  describe 'PATCH #update' do
    let(:theater) { FactoryBot.create(:theater, name: 'Returning House') }

    context 'when returning to the page the edit came from' do
      let(:params) { { id: theater.id, theater: { name: 'Renamed House' } } }

      it 'returns to the page carried in return_to' do
        patch :update, params: params.merge(return_to: '/admin/theaters?scope=analysis')
        expect(response).to redirect_to('/admin/theaters?scope=analysis')
      end

      it 'returns to the show page when no return_to is given' do
        patch :update, params: params
        expect(response).to redirect_to(admin_theater_path(theater))
      end

      it 'ignores an off-site return_to rather than redirecting to it' do
        patch :update, params: params.merge(return_to: 'https://evil.example.com')
        expect(response).to redirect_to(admin_theater_path(theater))

        patch :update, params: params.merge(return_to: '//evil.example.com/x')
        expect(response).to redirect_to(admin_theater_path(theater))
      end
    end

    it 'saves both donation appeals' do
      theater = FactoryBot.create(:theater, name: 'Appealing House')

      patch :update, params: { id: theater.id, theater: { donation_appeal: 'Love **{{theater}}**',
                                                          secondary_donation_appeal: 'We host {{company}}' } }

      expect(theater.reload).to have_attributes(donation_appeal: 'Love **{{theater}}**',
                                                secondary_donation_appeal: 'We host {{company}}')
    end
  end

  context 'when the user is a theater user' do
    let(:own_theater) do
      FactoryBot.create(:theater, name: 'Own Company', theater_class: Theater::VISITING, url: 'https://own.example.com')
    end
    let(:other_theater) { FactoryBot.create(:theater, name: 'Other Company') }
    let(:theater_user) { FactoryBot.create(:user, :producer, theaters: [own_theater]) }
    let(:changes) do
      { name: 'Renamed Company', url: 'https://renamed.example.com', theater_class: Theater::RESIDENT,
        status: Theater::INACTIVE, default_service_items: 'None', donation_appeal: 'New appeal' }
    end

    before { allow(controller).to receive(:current_user).and_return(theater_user) }

    include DatatableRowIdParams

    def expect_refused
      expect(response).to redirect_to(root_path)
      expect(flash[:alert]).to be_present
    end

    it 'shows their own theater without an edit link' do
      get :show, params: { id: own_theater.id }

      expect(response).to have_http_status(:ok)
      expect(response.body).to include('Own Company')
      expect(response.body).not_to include('Edit theater')
      expect(response.body).not_to include(edit_admin_theater_path(own_theater))
    end

    it "does not show another company's theater" do
      get :show, params: { id: other_theater.id }

      expect_refused
    end

    it 'lists their own theater with no edit or destroy action' do
      other_theater
      get :index, format: :json, params: datatable_row_id_params(%w[name home theater_class actions])

      rows = response.parsed_body['data']
      expect(rows.size).to eq(1)
      expect(rows.first['name']).to include('Own Company')
      expect(rows.first['actions']).not_to include('Edit')
      expect(rows.first['actions']).not_to include('Destroy')
    end

    it 'does not open the edit form for their own theater' do
      get :edit, params: { id: own_theater.id }

      expect_refused
      expect(response.body).not_to include('theater[theater_class]')
    end

    it 'does not update their own theater' do
      expect { patch :update, params: { id: own_theater.id, theater: changes } }
        .not_to(change { own_theater.reload.attributes })

      expect_refused
    end

    it 'does not update their own theater when only the link is changed' do
      expect { patch :update, params: { id: own_theater.id, theater: { url: 'https://renamed.example.com' } } }
        .not_to(change { own_theater.reload.attributes })

      expect_refused
    end

    it 'does not destroy their own theater' do
      delete :destroy, params: { id: own_theater.id }

      expect_refused
      expect(Theater.exists?(own_theater.id)).to be true
    end

    it "does not open the edit form for another company's theater" do
      get :edit, params: { id: other_theater.id }

      expect_refused
      expect(response.body).not_to include('theater[theater_class]')
    end

    it "does not update another company's theater" do
      expect { patch :update, params: { id: other_theater.id, theater: changes } }
        .not_to(change { other_theater.reload.attributes })

      expect_refused
    end

    it "does not destroy another company's theater" do
      delete :destroy, params: { id: other_theater.id }

      expect_refused
      expect(Theater.exists?(other_theater.id)).to be true
    end

    it 'does not update their own theater through PUT, XML or the route nested under a user' do
      expect do
        put :update, params: { id: own_theater.id, theater: changes }
        patch :update, format: :xml, params: { id: own_theater.id, theater: changes }
        patch :update, params: { user_id: theater_user.id, id: own_theater.id, theater: changes }
      end.not_to(change { own_theater.reload.attributes })

      expect(response).not_to have_http_status(:ok)
    end

    it 'does not update any theater they belong to when they have several' do
      second = FactoryBot.create(:theater, name: 'Second Company', theater_class: Theater::VISITING)
      theater_user.theaters << second

      expect { patch :update, params: { id: second.id, theater: changes } }
        .not_to(change { second.reload.attributes })

      expect_refused
    end

    it 'does not open the new theater form or create a theater' do
      get :new
      expect_refused

      expect { post :create, params: { theater: { name: 'Brand New Company' } } }.not_to change(Theater, :count)
      expect_refused
    end
  end

  context 'when the user is a box office user' do
    let(:theater) { FactoryBot.create(:theater, name: 'Staffed Company', theater_class: Theater::VISITING) }

    before { allow(controller).to receive(:current_user).and_return(FactoryBot.create(:user, :box_office)) }

    it 'shows the edit link and opens the edit form' do
      get :show, params: { id: theater.id }
      expect(response.body).to include(edit_admin_theater_path(theater))

      get :edit, params: { id: theater.id }
      expect(response).to have_http_status(:ok)
      expect(response.body).to include('theater[theater_class]')
    end

    it 'is refused when deleting a theater, which stays' do
      delete :destroy, params: { id: theater.id }

      expect(Theater.exists?(theater.id)).to be true
    end

    it 'updates the theater, including its class' do
      patch :update, params: { id: theater.id, theater: { name: 'Restaffed Company', theater_class: Theater::RESIDENT } }

      expect(theater.reload).to have_attributes(name: 'Restaffed Company', theater_class: Theater::RESIDENT)
    end
  end

  context 'when the user is an administrator' do
    let(:theater) { FactoryBot.create(:theater, name: 'Managed Company', theater_class: Theater::VISITING) }

    it 'shows the edit link and offers the class on the edit form' do
      get :show, params: { id: theater.id }
      expect(response.body).to include(edit_admin_theater_path(theater))

      get :edit, params: { id: theater.id }
      expect(response.body).to include('theater[theater_class]')
    end

    it 'updates the theater, including its class and status' do
      patch :update, params: { id: theater.id, theater: { name: 'Remanaged Company', theater_class: Theater::RESIDENT,
                                                          status: Theater::INACTIVE, url: 'https://managed.example.com' } }

      expect(theater.reload).to have_attributes(name: 'Remanaged Company', theater_class: Theater::RESIDENT,
                                                status: Theater::INACTIVE, url: 'https://managed.example.com')
    end

    it 'destroys a theater with no productions' do
      delete :destroy, params: { id: theater.id }

      expect(Theater.exists?(theater.id)).to be false
    end
  end

  describe 'GET #show appeals tab' do
    it 'shows the stored default appeal as markdown' do
      theater = FactoryBot.create(:theater, name: 'Shown House', donation_appeal: 'Love **us**')

      get :show, params: { id: theater.id }

      expect(response.body).to include('Default appeal').and include('<strong>us</strong>')
    end

    it 'shows the secondary appeal for the default theater' do
      default_theater = FactoryBot.create(:theater, name: 'Default House', theater_class: Theater::DEFAULT)

      get :show, params: { id: default_theater.id }

      expect(response.body).to include('Secondary appeal')
    end

    it 'omits the secondary appeal for any other theater' do
      visiting = FactoryBot.create(:theater, name: 'Visiting House', theater_class: Theater::VISITING)

      get :show, params: { id: visiting.id }

      expect(response.body).not_to include('Secondary appeal')
    end
  end

  describe 'GET #search' do
    let!(:named) { FactoryBot.create(:theater, name: 'Pickerton Playhouse') }
    let!(:tagged) do
      FactoryBot.create(:theater, name: 'Elsewhere Stage').tap { |t| t.update!(tag_names: 'pickers') }
    end

    def search_json(query)
      get :search, params: { q: query }, format: :json
      response.parsed_body
    end

    it 'returns name matches, a tag group and tag matches for an admin' do
      results = search_json('picker')

      expect(results).to include(a_hash_including('id' => named.id, 'label' => 'Pickerton Playhouse',
                                                  'match_kind' => 'name'))
      expect(results).to include(a_hash_including('group_key' => 'tag:pickers',
                                                  'theaters' => [{ 'id' => tagged.id, 'name' => 'Elsewhere Stage' }]))
      expect(results).to include(a_hash_including('id' => tagged.id, 'match_kind' => 'tag'))
    end

    it 'returns an empty list for a blank query' do
      expect(search_json('  ')).to eq([])
    end

    it 'returns every matching theater to a box office user' do
      allow(controller).to receive(:current_user).and_return(FactoryBot.create(:user, is_box_office_user: true))

      expect(search_json('picker').pluck('id')).to include(named.id, tagged.id)
    end

    context 'when the user is a theater user' do
      let!(:own) { FactoryBot.create(:theater, name: 'Pickerton Annex') }

      before do
        allow(controller).to receive(:current_user).and_return(FactoryBot.create(:user, theaters: [own]))
      end

      it 'returns only their own theaters by name' do
        expect(search_json('Pickerton').pluck('id')).to contain_exactly(own.id)
      end

      it 'lists only their own theaters in a tag group' do
        own.update!(tag_names: 'annexes')
        FactoryBot.create(:theater, name: 'Other Annex').update!(tag_names: 'annexes')

        group = search_json('annexes').find { |r| r['group_key'] == 'tag:annexes' }

        expect(group['theaters']).to eq([{ 'id' => own.id, 'name' => 'Pickerton Annex' }])
      end

      it 'omits a tag group with none of their theaters' do
        expect(search_json('pickers').pluck('group_key')).not_to include('tag:pickers')
      end
    end

    it 'answers an anonymous request with 401 and no data' do
      allow(controller).to receive(:current_user).and_return(nil)

      get :search, params: { q: 'Pickerton' }, format: :json

      expect(response).to have_http_status(:unauthorized)
      expect(response.body).to be_empty
    end
  end

  describe 'DELETE destroy' do
    let!(:theater) { FactoryBot.create(:theater, name: 'Closing House') }

    it 'is refused to box office staff' do
      allow(controller).to receive(:current_user).and_return(FactoryBot.create(:user, is_box_office_user: true))

      delete :destroy, params: { id: theater.id }

      expect(response).to redirect_to(root_path)
      expect(Theater.exists?(theater.id)).to be true
    end

    it 'deletes the theater for an administrator' do
      delete :destroy, params: { id: theater.id }

      expect(Theater.exists?(theater.id)).to be false
    end
  end
end
