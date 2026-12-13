require 'rails_helper'

RSpec.describe Admin::VisitBlocksController, type: :controller do
  render_views

  let(:admin_user)      { FactoryBot.create(:admin_user) }
  let(:box_office_user) { FactoryBot.create(:user, is_box_office_user: true) }
  let(:theater_user)    { FactoryBot.create(:user) }

  let!(:location) { FactoryBot.create(:location, name: 'Main Building', home: true, pickup_point: 'box office') }
  let!(:other_location) { FactoryBot.create(:location, name: 'Annex', pickup_point: 'front desk') }
  let!(:stage) { FactoryBot.create(:venue, name: 'Stage Two', location: location) }
  let!(:studio) { FactoryBot.create(:venue, name: 'Studio One', location: location) }
  let!(:annex_room) { FactoryBot.create(:venue, name: 'Annex Room', location: other_location) }

  let!(:first_block) { FactoryBot.create(:visit_block, location: location, title: 'Parking help') }
  let!(:second_block) { FactoryBot.create(:visit_block, location: location, title: 'Bar menu') }

  let(:blocks_path) { admin_location_path(location, anchor: 'visit-blocks') }

  def block_params(**overrides)
    { title: 'Accessibility', body: 'Elevator by the **east** door.', kind: VisitBlock::TEXT }.merge(overrides)
  end

  def order_at(of_location)
    VisitBlock.where(location: of_location).order(:position, :id).pluck(:title)
  end

  shared_examples 'a visit block manager' do
    it 'renders the new form' do
      get :new, params: { location_id: location.id }

      expect(response).to have_http_status(:ok)
      expect(response.body).to include('Stage Two')
    end

    it 'renders the edit form' do
      get :edit, params: { location_id: location.id, id: first_block.id }

      expect(response).to have_http_status(:ok)
      expect(response.body).to include('Parking help')
    end

    it 'creates a block last at the location and returns to the block list' do
      expect do
        post :create, params: { location_id: location.id, visit_block: block_params }
      end.to change(VisitBlock, :count).by(1)

      expect(response).to redirect_to(blocks_path)
      expect(flash[:notice]).to eq("Block 'Accessibility' was added.")
      expect(order_at(location)).to eq(['Parking help', 'Bar menu', 'Accessibility'])
    end

    it 'updates a block and returns to the block list' do
      patch :update, params: { location_id: location.id, id: first_block.id,
                               visit_block: { title: 'Parking and transit' } }

      expect(first_block.reload.title).to eq('Parking and transit')
      expect(response).to redirect_to(blocks_path)
    end

    it 'moves a block and returns to the block list' do
      patch :move_up, params: { location_id: location.id, id: second_block.id }

      expect(order_at(location)).to eq(['Bar menu', 'Parking help'])
      expect(response).to redirect_to(blocks_path)
    end

    it 'destroys a block and returns to the block list' do
      expect do
        delete :destroy, params: { location_id: location.id, id: first_block.id }
      end.to change(VisitBlock, :count).by(-1)

      expect(response).to redirect_to(blocks_path)
    end
  end

  describe 'as an admin' do
    before { allow(controller).to receive(:current_user).and_return(admin_user) }

    it_behaves_like 'a visit block manager'
  end

  describe 'as a box office user' do
    before { allow(controller).to receive(:current_user).and_return(box_office_user) }

    it_behaves_like 'a visit block manager'

    describe 'POST #create' do
      it 're-renders the form and creates nothing when a text block has no body' do
        expect do
          post :create, params: { location_id: location.id, visit_block: block_params(body: '') }
        end.not_to change(VisitBlock, :count)

        expect(response).to render_template(:new)
      end

      it 'ignores a submitted status param' do
        post :create, params: { location_id: location.id, visit_block: block_params(status: 'Inactive') }

        expect(response).to redirect_to(blocks_path)
        expect(order_at(location)).to eq(['Parking help', 'Bar menu', 'Accessibility'])
      end

      it 'creates the built-in seating block without a body' do
        post :create, params: { location_id: location.id,
                                visit_block: block_params(kind: VisitBlock::SEATING_POLICY, body: '',
                                                          title: 'Seating') }

        expect(VisitBlock.find_by!(title: 'Seating')).to be_seating_policy
      end

      it 'refuses a second seating block at the same location' do
        FactoryBot.create(:visit_block, :seating_policy, location: location)

        expect do
          post :create, params: { location_id: location.id,
                                  visit_block: block_params(kind: VisitBlock::SEATING_POLICY, body: '') }
        end.not_to change(VisitBlock, :count)

        expect(response).to render_template(:new)
      end

      it 'limits the block to the chosen venues when venue_scope is some' do
        post :create, params: { location_id: location.id,
                                visit_block: block_params(venue_scope: VisitBlock::SOME_VENUES,
                                                          venue_ids: ['', studio.id.to_s]) }

        created = VisitBlock.find_by!(title: 'Accessibility')
        expect(created.venues).to eq([studio])
        expect(created.applies_to?(stage)).to be false
      end

      it 'applies the block to every venue when venue_scope is all, whatever boxes are checked' do
        post :create, params: { location_id: location.id,
                                visit_block: block_params(venue_scope: VisitBlock::ALL_VENUES,
                                                          venue_ids: ['', studio.id.to_s]) }

        expect(VisitBlock.find_by!(title: 'Accessibility').venues).to be_empty
      end

      it 're-renders the form when venue_scope is some but no venue is checked' do
        expect do
          post :create, params: { location_id: location.id,
                                  visit_block: block_params(venue_scope: VisitBlock::SOME_VENUES, venue_ids: ['']) }
        end.not_to change(VisitBlock, :count)

        expect(response).to render_template(:new)
        expect(response.body).to include('choose at least one venue')
      end

      it 'rejects a venue from another location' do
        expect do
          post :create, params: { location_id: location.id,
                                  visit_block: block_params(venue_scope: VisitBlock::SOME_VENUES,
                                                            venue_ids: [annex_room.id.to_s]) }
        end.not_to change(VisitBlock, :count)

        expect(response).to render_template(:new)
        expect(response.body).to include('must all be at this location')
      end

      it 'creates the block at the location in the URL whatever location_id is posted' do
        post :create, params: { location_id: location.id,
                                visit_block: block_params.merge(location_id: other_location.id) }

        expect(VisitBlock.find_by!(title: 'Accessibility').location).to eq(location)
      end

      it 'creates a digital ticket block' do
        post :create, params: { location_id: location.id,
                                visit_block: block_params(kind: VisitBlock::DIGITAL_TICKET, title: 'Your ticket',
                                                          body: 'Show this code at the door.') }

        expect(response).to redirect_to(blocks_path)
        expect(VisitBlock.find_by!(title: 'Your ticket')).to be_digital_ticket
      end

      it 'creates a non-digital ticket block' do
        post :create, params: { location_id: location.id,
                                visit_block: block_params(kind: VisitBlock::NON_DIGITAL_TICKET, title: 'Pickup',
                                                          body: 'Collect your tickets at the box office.') }

        expect(response).to redirect_to(blocks_path)
        expect(VisitBlock.find_by!(title: 'Pickup')).to be_non_digital_ticket
      end

      it 'shows the non-digital overlap message when a second all-venues non-digital block is added' do
        FactoryBot.create(:visit_block, :non_digital_ticket, location: location)

        expect do
          post :create, params: { location_id: location.id,
                                  visit_block: block_params(kind: VisitBlock::NON_DIGITAL_TICKET) }
        end.not_to change(VisitBlock, :count)

        expect(response).to render_template(:new)
        expect(response.body).to include('overlap another non-digital ticket block')
      end

      it 're-renders the form and creates nothing when a digital ticket block has no body' do
        expect do
          post :create, params: { location_id: location.id,
                                  visit_block: block_params(kind: VisitBlock::DIGITAL_TICKET, body: '') }
        end.not_to change(VisitBlock, :count)

        expect(response).to render_template(:new)
      end

      it 'shows the overlap message when a second all-venues digital block is added' do
        FactoryBot.create(:visit_block, :digital_ticket, location: location)

        expect do
          post :create, params: { location_id: location.id,
                                  visit_block: block_params(kind: VisitBlock::DIGITAL_TICKET) }
        end.not_to change(VisitBlock, :count)

        expect(response).to render_template(:new)
        expect(response.body).to include('only one')
      end
    end

    describe 'GET #new' do
      it 'offers the digital ticket kind' do
        get :new, params: { location_id: location.id }

        options = Nokogiri::HTML(response.body).css('select[name="visit_block[kind]"] option')
        expect(options.map { |option| [option.text.strip, option['value']] })
          .to include(['Digital ticket', VisitBlock::DIGITAL_TICKET])
      end

      it 'offers the non-digital ticket kind' do
        get :new, params: { location_id: location.id }

        options = Nokogiri::HTML(response.body).css('select[name="visit_block[kind]"] option')
        expect(options.map { |option| [option.text.strip, option['value']] })
          .to include(['Non-digital ticket', VisitBlock::NON_DIGITAL_TICKET])
        expect(response.body).not_to include('Text: your own wording')
      end
    end

    describe 'PATCH #update' do
      it 'clears previously selected venues when venue_scope becomes all' do
        first_block.update!(venues: [stage])

        patch :update, params: { location_id: location.id, id: first_block.id,
                                 visit_block: { venue_scope: VisitBlock::ALL_VENUES, venue_ids: [''] } }

        expect(first_block.reload.venues).to be_empty
        expect(response).to redirect_to(blocks_path)
      end

      it 'limits an unrestricted block to the chosen venues' do
        patch :update, params: { location_id: location.id, id: first_block.id,
                                 visit_block: { venue_scope: VisitBlock::SOME_VENUES,
                                                venue_ids: ['', stage.id.to_s] } }

        expect(first_block.reload.venues).to eq([stage])
      end

      it 'does not change the kind of a block' do
        patch :update, params: { location_id: location.id, id: first_block.id,
                                 visit_block: { kind: VisitBlock::SEATING_POLICY, title: 'Renamed' } }

        expect(first_block.reload.kind).to eq(VisitBlock::TEXT)
        expect(first_block.title).to eq('Renamed')
      end

      it 're-renders the form when the title is blanked' do
        patch :update, params: { location_id: location.id, id: first_block.id, visit_block: { title: '' } }

        expect(response).to render_template(:edit)
        expect(first_block.reload.title).to eq('Parking help')
      end

      it 'rejects a venue from another location' do
        patch :update, params: { location_id: location.id, id: first_block.id,
                                 visit_block: { venue_scope: VisitBlock::SOME_VENUES,
                                                venue_ids: [annex_room.id.to_s] } }

        expect(response).to render_template(:edit)
        expect(first_block.reload.venues).to be_empty
      end
    end

    describe 'moving blocks' do
      let!(:third_block) { FactoryBot.create(:visit_block, location: location, title: 'Coat check') }

      it 'moves a block up' do
        patch :move_up, params: { location_id: location.id, id: third_block.id }

        expect(order_at(location)).to eq(['Parking help', 'Coat check', 'Bar menu'])
        expect(response).to redirect_to(blocks_path)
        expect(flash[:notice]).to eq("Block 'Coat check' was moved up.")
      end

      it 'moves a block down' do
        patch :move_down, params: { location_id: location.id, id: first_block.id }

        expect(order_at(location)).to eq(['Bar menu', 'Parking help', 'Coat check'])
        expect(response).to redirect_to(blocks_path)
        expect(flash[:notice]).to eq("Block 'Parking help' was moved down.")
      end

      it 'leaves the order unchanged when moving the first block up' do
        patch :move_up, params: { location_id: location.id, id: first_block.id }

        expect(order_at(location)).to eq(['Parking help', 'Bar menu', 'Coat check'])
        expect(response).to redirect_to(blocks_path)
        expect(flash[:notice]).to eq("Block 'Parking help' cannot move further up.")
      end

      it 'leaves the order unchanged when moving the last block down' do
        patch :move_down, params: { location_id: location.id, id: third_block.id }

        expect(order_at(location)).to eq(['Parking help', 'Bar menu', 'Coat check'])
        expect(response).to redirect_to(blocks_path)
        expect(flash[:notice]).to eq("Block 'Coat check' cannot move further down.")
      end
    end

    describe 'DELETE #destroy' do
      it 'removes the block and leaves the others' do
        delete :destroy, params: { location_id: location.id, id: first_block.id }

        expect(VisitBlock.exists?(first_block.id)).to be false
        expect(order_at(location)).to eq(['Bar menu'])
        expect(flash[:notice]).to eq("Block 'Parking help' was removed.")
      end
    end

    describe "a block of another location reached through this location's URL" do
      let!(:annex_block) { FactoryBot.create(:visit_block, location: other_location, title: 'Annex parking') }

      it 'does not render its edit form' do
        get :edit, params: { location_id: location.id, id: annex_block.id }

        expect(response).not_to have_http_status(:ok)
        expect(response.body).not_to include('Annex parking')
      end

      it 'does not update it' do
        patch :update, params: { location_id: location.id, id: annex_block.id, visit_block: { title: 'Hijacked' } }

        expect(annex_block.reload.title).to eq('Annex parking')
        expect(response).not_to redirect_to(blocks_path)
      end

      it 'does not destroy it' do
        delete :destroy, params: { location_id: location.id, id: annex_block.id }

        expect(VisitBlock.exists?(annex_block.id)).to be true
        expect(response).not_to redirect_to(blocks_path)
      end

      it 'does not move it' do
        FactoryBot.create(:visit_block, location: other_location, title: 'Annex bar')

        patch :move_down, params: { location_id: location.id, id: annex_block.id }

        expect(order_at(other_location)).to eq(['Annex parking', 'Annex bar'])
        expect(response).not_to redirect_to(blocks_path)
      end
    end
  end

  describe 'as a theater user' do
    before { allow(controller).to receive(:current_user).and_return(theater_user) }

    it 'denies the new form' do
      get :new, params: { location_id: location.id }
      expect(response).to redirect_to(root_path)
    end

    it 'denies the edit form' do
      get :edit, params: { location_id: location.id, id: first_block.id }
      expect(response).to redirect_to(root_path)
    end

    it 'denies creating a block' do
      expect do
        post :create, params: { location_id: location.id, visit_block: block_params }
      end.not_to change(VisitBlock, :count)
      expect(response).to redirect_to(root_path)
    end

    it 'denies updating a block' do
      patch :update, params: { location_id: location.id, id: first_block.id, visit_block: { title: 'Hijacked' } }

      expect(response).to redirect_to(root_path)
      expect(first_block.reload.title).to eq('Parking help')
    end

    it 'denies destroying a block' do
      delete :destroy, params: { location_id: location.id, id: first_block.id }

      expect(response).to redirect_to(root_path)
      expect(VisitBlock.exists?(first_block.id)).to be true
    end

    it 'denies moving a block up' do
      patch :move_up, params: { location_id: location.id, id: second_block.id }

      expect(response).to redirect_to(root_path)
      expect(order_at(location)).to eq(['Parking help', 'Bar menu'])
    end

    it 'denies moving a block down' do
      patch :move_down, params: { location_id: location.id, id: first_block.id }

      expect(response).to redirect_to(root_path)
      expect(order_at(location)).to eq(['Parking help', 'Bar menu'])
    end
  end

  describe 'a location whose stored name opens with a capital article' do
    before do
      location.update!(name: 'The Annex')
      allow(controller).to receive(:current_user).and_return(admin_user)
    end

    it 'lower-cases the article in the all-venues label' do
      get :new, params: { location_id: location.id }

      expect(response.body).to include('All venues at the Annex')
    end
  end
end
