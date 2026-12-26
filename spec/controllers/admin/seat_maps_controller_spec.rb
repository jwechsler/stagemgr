require 'rails_helper'
require Rails.root.join('spec/support/authorization_stub')

RSpec.describe Admin::SeatMapsController, type: :controller do
  describe '#update_geometry' do
    let(:seat_map) { FactoryBot.create(:seat_map, seat_count: 0) }

    def import_csv(content)
      file = Tempfile.new(['geometry', '.csv'])
      file.write(content)
      file.flush
      controller.instance_variable_set(:@seat_map, seat_map)
      controller.send(:update_geometry, file)
    ensure
      file.close!
    end

    it 'imports zones when the optional zone column is present (normalized)' do
      import_csv(<<~CSV)
        location,row,sequence,origin-x,origin-y,width,height,feature,zone
        AA1,AA,1,10,10,5,5,,B
        AA2,AA,2,20,10,5,5,,a
      CSV

      expect(seat_map.seats.find_by(location: 'AA1').zone).to eq('B')
      expect(seat_map.seats.find_by(location: 'AA2').zone).to eq('A')
    end

    it 'preserves existing zones when the zone column is absent' do
      seat = FactoryBot.create(:seat, seat_map: seat_map, location: 'AA1', row: 'AA',
                                      seat_number: 1, zone: 'B2')

      import_csv(<<~CSV)
        location,row,sequence,origin-x,origin-y,width,height,feature
        AA1,AA,1,99,88,5,5,
      CSV

      seat.reload
      expect(seat.origin_x).to eq(99)
      expect(seat.origin_y).to eq(88)
      expect(seat.zone).to eq('B2')
    end
  end

  describe 'seat map editor endpoints' do
    let(:venue) { FactoryBot.create(:venue) }
    let(:seat_map) { FactoryBot.create(:seat_map, venue: venue, seat_count: 3) }

    before do
      user_double = double('User', id: 1, email: 'admin@example.com', role: User::ADMIN, permission_level: User::ADMIN,
                                   theater_ids: [], is_box_office_user?: false,
                                   is_theater_user?: false, is_resident?: false, can?: true)
      # Admin::ApplicationController#current_ability asks the user, like User#ability.
      allow(user_double).to receive(:ability).and_return(Ability.new(user_double))
      allow(controller).to receive(:current_user).and_return(user_double)
      stub_authorization
    end

    # Measured by SeatMap#save_image_dimensions on save; not square, so a
    # width/height swap would show.
    def uploaded_png(width, height, bytes: nil)
      file = Tempfile.new(['map', '.png'])
      file.binmode
      file.write(bytes || Vips::Image.black(width, height).write_to_buffer('.png'))
      file.rewind
      Rack::Test::UploadedFile.new(file.path, 'image/png', true, original_filename: 'map.png')
    end

    def geometry_header
      'location,row,sequence,origin-x,origin-y,width,height,feature'
    end

    def uploaded_geometry(content)
      file = Tempfile.new(['geometry', '.csv'])
      file.write(content)
      file.rewind
      Rack::Test::UploadedFile.new(file.path, 'text/csv', original_filename: 'geometry.csv')
    end

    def sold!(seat)
      FactoryBot.create(:performance).tap do |perf|
        SeatAssignment.create!(seat: seat, performance: perf, status: SeatAssignment::ASSIGNED,
                               order_uuid: SecureRandom.uuid)
      end
    end

    describe 'GET #index (datatable JSON)' do
      # The venue factory creates a seat map of its own, so pick our row out of
      # the response by the editor link in its label.
      def row_for(seat_map)
        response.parsed_body['data'].find { |row| row['label'].include?("/seat_maps/#{seat_map.id}/") }
      end

      def datatable_params
        column = { name: '', searchable: 'true', orderable: 'true', search: { value: '', regex: 'false' } }
        {
          venue_id: venue.id, draw: '1', start: '0', length: '10',
          search: { value: '', regex: 'false' },
          order: { '0' => { column: '0', dir: 'asc' } },
          columns: {
            '0' => column.merge(data: 'label'),
            '1' => column.merge(data: 'preview'),
            '2' => column.merge(data: 'actions')
          }
        }
      end

      it 'renders an SVG preview with seat circles when a base image is attached' do
        seat_map.update!(base_image_map: uploaded_png(100, 60))

        get :index, params: datatable_params, format: :json
        expect(response).to be_successful

        preview = row_for(seat_map)['preview']
        expect(preview).to include('<svg')
        expect(preview).to include('viewBox="0 0 100 60"')
        expect(preview.scan('<circle').length).to eq(3)
      end

      it 'wraps the SVG preview in a link to the seat map editor, the same destination as the label' do
        seat_map.update!(base_image_map: uploaded_png(100, 60))

        get :index, params: datatable_params, format: :json
        expect(response).to be_successful

        row = row_for(seat_map)
        label_href = Nokogiri::HTML.fragment(row['label']).at_css('a')['href']
        preview = Nokogiri::HTML.fragment(row['preview'])
        links = preview.css('a')
        expect(links.size).to eq(1)
        expect(preview.element_children.map(&:name)).to eq(['a'])

        link = links.first
        expect(link['href']).to eq(label_href)
        expect(link['href']).to end_with("/seat_maps/#{seat_map.id}/editor")
        expect(link.css('svg').size).to eq(1)
        expect(link['title']).to eq("Open #{seat_map.label} in the editor")
        expect(link['aria-label']).to eq("Open #{seat_map.label} in the editor")
      end

      it 'fills the seats of a zoned map with their zone colour' do
        seat_map.update!(base_image_map: uploaded_png(100, 60), present_as_zoned: true)

        get :index, params: datatable_params, format: :json

        preview = Nokogiri::HTML.fragment(row_for(seat_map)['preview'])
        circles = preview.css('circle')
        expect(circles.size).to eq(3)
        circles.each do |circle|
          expect(circle['class']).to eq('seat available seat--zoned')
          expect(circle['style']).to eq("--zone-fill:#{ZoneHelper::ZONE_PALETTE[0]}")
        end
      end

      it 'leaves the seats of an unzoned map unstyled' do
        seat_map.update!(base_image_map: uploaded_png(100, 60))

        get :index, params: datatable_params, format: :json

        preview = row_for(seat_map)['preview']
        expect(preview).not_to include('seat--zoned')
        expect(preview).not_to include('--zone-fill')
        expect(Nokogiri::HTML.fragment(preview).css('circle').pluck('class').uniq).to eq(['seat available'])
      end

      it 'renders a blank preview with no editor link when no base image is attached' do
        seat_map # create it, no attachment

        get :index, params: datatable_params, format: :json
        preview = row_for(seat_map)['preview']
        expect(preview).to eq('')
        expect(Nokogiri::HTML.fragment(preview).css('a')).to be_empty
      end
    end

    describe 'POST #create' do
      # The venue factory builds a seat map of its own; create it before counting.
      before { venue }

      it 'creates the seat map with the measured size of the uploaded image and returns to the venue' do
        expect do
          post :create, params: { venue_id: venue.id, seat_map: { label: 'Main Floor', base_image_map: uploaded_png(120, 40) } }
        end.to change(SeatMap, :count).by(1)

        expect(response).to redirect_to(admin_venue_path(venue))
        created = SeatMap.find_by(label: 'Main Floor', venue: venue)
        expect([created.original_width, created.original_height]).to eq([120, 40])
      end

      it 're-renders the form without creating a seat map when the image cannot be read' do
        broken = uploaded_png(0, 0, bytes: 'not an image')

        expect do
          post :create, params: { venue_id: venue.id, seat_map: { label: 'Broken Map', base_image_map: broken } }
        end.not_to change(SeatMap, :count)

        expect(response).to render_template(:new)
        expect(assigns(:seat_map).errors[:base_image_map]).to be_present
      end

      context 'with a geometry file' do
        def create_with(file)
          post :create, params: { venue_id: venue.id, seat_map: { label: 'Geometry Map', geometry_import: file } }
        end

        it 'creates the seat map, imports the seats and reports the count in the notice' do
          file = uploaded_geometry(<<~CSV)
            #{geometry_header}
            AA1,AA,1,10,10,5,5,
            AA2,AA,2,20,10,5,5,
          CSV

          expect { create_with(file) }.to change(SeatMap, :count).by(1).and change(Seat, :count).by(2)

          expect(response).to redirect_to(admin_venue_path(venue))
          created = SeatMap.find_by(label: 'Geometry Map', venue: venue)
          expect(created.seats.pluck(:location)).to contain_exactly('AA1', 'AA2')
          expect(flash[:notice]).to include('Imported 2 seats from geometry.csv.')
          expect(flash[:warning]).to be_nil
        end

        it 're-renders the form naming the missing column and creates nothing' do
          file = uploaded_geometry(<<~CSV)
            location,row,origin-x,origin-y,width,height,feature
            AA1,AA,10,10,5,5,
          CSV

          counts = -> { [SeatMap.count, Seat.count] }
          expect { create_with(file) }.not_to change(&counts)

          expect(response).to render_template(:new)
          expect(flash[:error]).to include('Missing required column: sequence')
        end

        it 'imports the good rows and warns about the skipped lines' do
          file = uploaded_geometry(<<~CSV)
            #{geometry_header}
            AA1,AA,1,10,10,5,5,
            AA2,,2,20,10,5,5,
            AA3,AA,3,30,10,5,5,
          CSV

          expect { create_with(file) }.to change(Seat, :count).by(2)

          expect(response).to redirect_to(admin_venue_path(venue))
          expect(flash[:notice]).to include('Imported 2 seats')
          expect(flash[:warning]).to include('1 row was skipped')
          expect(flash[:warning]).to include('line 3 (location AA2)')
        end

        it 'imports only the good seat and warns about a row with a non-numeric origin-x' do
          file = uploaded_geometry(<<~CSV)
            #{geometry_header}
            AA1,AA,1,10,10,5,5,
            AA2,AA,2,abc,10,5,5,
          CSV

          expect { create_with(file) }.to change(Seat, :count).by(1)

          expect(response).to redirect_to(admin_venue_path(venue))
          created = SeatMap.find_by(label: 'Geometry Map', venue: venue)
          expect(created.seats.pluck(:location)).to eq(['AA1'])
          expect(flash[:warning]).to include('line 3 (location AA2)')
          expect(flash[:warning]).to include('origin-x')
        end

        it 'imports the seats and warns about an overflow block with no wheelchair seat' do
          file = uploaded_geometry(<<~CSV)
            #{geometry_header},block
            AA1,AA,1,10,10,5,5,overflow,W1
            AA2,AA,2,20,10,5,5,,
          CSV

          expect { create_with(file) }.to change(Seat, :count).by(2)

          expect(response).to redirect_to(admin_venue_path(venue))
          expect(flash[:notice]).to include('Imported 2 seats')
          expect(flash[:warning]).to eq(
            'Block W1 has an overflow seat but no wheelchair or removable seat. Tag one in the seat map editor.'
          )
        end
      end
    end

    describe 'PATCH #update with a geometry file' do
      before { seat_map }

      def update_with(file, label: 'Renamed Map')
        patch :update, params: { venue_id: venue.id, id: seat_map.id,
                                 seat_map: { label: label, geometry_import: file } }
      end

      it 're-renders the form with an error and applies none of the submitted changes' do
        original_label = seat_map.label
        file = uploaded_geometry(<<~CSV)
          location,row,sequence,origin-x,origin-y,width,feature
          AA1,AA,1,10,10,5,
        CSV

        expect { update_with(file) }.not_to change(Seat, :count)

        expect(response).to render_template(:edit)
        expect(flash[:error]).to include('Missing required column: height')
        expect(seat_map.reload.label).to eq(original_label)
      end

      it 'updates existing seats, adds new ones and redirects with the notice' do
        existing = seat_map.seats.first
        file = uploaded_geometry(<<~CSV)
          #{geometry_header}
          #{existing.location},#{existing.row},#{existing.seat_number},321,654,5,5,
          ZZ1,ZZ,1,10,10,5,5,
        CSV

        expect { update_with(file) }.to change(Seat, :count).by(1)

        expect(response).to redirect_to(admin_venue_path(venue))
        expect([existing.reload.origin_x, existing.origin_y]).to eq([321, 654])
        expect(seat_map.seats.reload.find_by(location: 'ZZ1')).to be_present
        expect(seat_map.reload.label).to eq('Renamed Map')
        expect(flash[:notice]).to include("SeatMap 'Renamed Map' was successfully updated.")
        expect(flash[:notice]).to include('Imported 2 seats from geometry.csv.')
      end
    end

    describe 'DELETE #destroy' do
      it 'redirects with an error when the map cannot be deleted' do
        FactoryBot.create(:production, seat_map: seat_map, venue: venue)

        delete :destroy, params: { venue_id: venue.id, id: seat_map.id }

        expect(response).to redirect_to(admin_venue_path(venue))
        expect(flash[:error]).to be_present
      end
    end

    describe 'GET #show' do
      it 'redirects to the seat map editor' do
        get :show, params: { venue_id: venue.id, id: seat_map.id }
        expect(response).to redirect_to(editor_admin_venue_seat_map_path(venue, seat_map))
      end
    end

    describe 'GET #editor_data' do
      it 'returns seats with zone and deletable flags' do
        sold_seat = seat_map.seats.first
        sold!(sold_seat)

        get :editor_data, params: { venue_id: venue.id, id: seat_map.id }, format: :json
        expect(response).to be_successful
        body = response.parsed_body

        expect(body['seat_map']['id']).to eq(seat_map.id)
        expect(body['seats'].length).to eq(3)
        by_id = body['seats'].index_by { |s| s['id'] }
        expect(by_id[sold_seat.id]['deletable']).to be false
        (seat_map.seats - [sold_seat]).each do |seat|
          expect(by_id[seat.id]['deletable']).to be true
          expect(by_id[seat.id]['zone']).to eq('A')
        end
      end

      it 'includes each seat block code' do
        blocked, unblocked = seat_map.seats.order(:id).first(2)
        blocked.update!(feature: 'wheelchair', block_code: 'W1')

        get :editor_data, params: { venue_id: venue.id, id: seat_map.id }, format: :json
        by_id = response.parsed_body['seats'].index_by { |s| s['id'] }

        expect(by_id[blocked.id]).to include('block_code' => 'W1', 'feature' => 'wheelchair')
        expect(by_id[unblocked.id]).to include('block_code' => nil)
      end
    end

    describe 'POST #bulk_update_seats' do
      it 'releases the hold on an overflow seat retagged as a plain seat for an upcoming performance' do
        allow(Resque).to receive(:enqueue)
        wheelchair, overflow = seat_map.seats.order(:id).first(2)
        wheelchair.update!(feature: Seat::WHEELCHAIR, block_code: 'W1')
        overflow.update!(feature: Seat::OVERFLOW, block_code: 'W1')
        production = FactoryBot.create(:production, seat_map: seat_map, venue: venue)
        performance = FactoryBot.create(:performance, production: production, performance_date: Date.current + 1.day)
        seat_map.create_inventory_for_performance(performance)
        held = SeatAssignment.find_by!(performance: performance, seat: overflow)
        held.update_columns(status: SeatAssignment::BROKEN)

        post :bulk_update_seats, format: :json,
                                 params: { venue_id: venue.id, id: seat_map.id,
                                           seats: [{ op: 'update', id: overflow.id, feature: '', block_code: '' }] }

        expect(response).to be_successful
        expect(overflow.reload).to have_attributes(feature: nil, block_code: nil)
        expect(held.reload.status).to eq(SeatAssignment::AVAILABLE)
      end

      it 'creates, updates and maps client ids in one batch' do
        target = seat_map.seats.first
        post :bulk_update_seats, format: :json,
                                 params: { venue_id: venue.id, id: seat_map.id,
                                           seats: [
                                             { op: 'update', id: target.id, origin_x: 111, origin_y: 222, zone: 'B' },
                                             { op: 'create', client_id: 'new-1', location: 'ZZ1', row: 'ZZ',
                                               seat_number: 1, origin_x: 10, origin_y: 20, width: 8, height: 8, zone: 'B' }
                                           ] }

        expect(response).to be_successful
        body = response.parsed_body
        expect(body['status']).to eq('ok')

        target.reload
        expect([target.origin_x, target.origin_y, target.zone]).to eq([111, 222, 'B'])

        new_seat = seat_map.seats.find_by(location: 'ZZ1')
        expect(new_seat).to be_present
        expect(body['id_map']['new-1']).to eq(new_seat.id)
      end

      it 'updates row and seat number without changing the location' do
        target = seat_map.seats.first
        location = target.location

        post :bulk_update_seats, format: :json,
                                 params: { venue_id: venue.id, id: seat_map.id,
                                           seats: [{ op: 'update', id: target.id, row: 'QQ', seat_number: 42 }] }

        expect(response).to have_http_status(:ok)
        expect(response.parsed_body['status']).to eq('ok')
        target.reload
        expect([target.row, target.seat_number, target.location]).to eq(['QQ', 42, location])
      end

      it 'rebuilds inventory for performances of productions using the map when a seat is added' do
        production = FactoryBot.create(:production, seat_map: seat_map, venue: venue)
        performance = FactoryBot.create(:performance, production: production)
        SeatAssignment.where(performance: performance).destroy_all
        seat_map.create_inventory_for_performance(performance)

        post :bulk_update_seats, format: :json,
                                 params: { venue_id: venue.id, id: seat_map.id,
                                           seats: [{ op: 'create', client_id: 'new-1', location: 'ZZ1', row: 'ZZ',
                                                     seat_number: 1, origin_x: 10, origin_y: 20, width: 8, height: 8 }] }

        expect(response).to be_successful
        new_seat = seat_map.seats.find_by(location: 'ZZ1')
        expect(SeatAssignment.where(performance: performance, seat: new_seat)).to exist
      end

      # Seat count is the effective capacity of every production using the map,
      # and capacity is cached in each performance's HouseCount. Nothing the
      # CalculateHouseCountsJob sweep watches changes when seats move, so the
      # editor's save has to leave a refresh behind for each such production.
      it 'queues a house count refresh for productions using the map when the seat count changes' do
        production = FactoryBot.create(:production, seat_map: seat_map, venue: venue)
        allow(Resque).to receive(:enqueue)

        expect(Resque).to receive(:enqueue).with(RefreshProductionHouseCountsJob, production.id)

        post :bulk_update_seats, format: :json,
                                 params: { venue_id: venue.id, id: seat_map.id,
                                           seats: [{ op: 'create', client_id: 'new-9', location: 'ZZ9', row: 'ZZ',
                                                     seat_number: 9, origin_x: 10, origin_y: 20, width: 8, height: 8 }] }

        expect(response).to be_successful
      end

      it 'does not queue a house count refresh for geometry-only edits' do
        FactoryBot.create(:production, seat_map: seat_map, venue: venue)
        seat = seat_map.seats.first
        allow(Resque).to receive(:enqueue)

        expect(Resque).not_to receive(:enqueue).with(RefreshProductionHouseCountsJob, anything)

        post :bulk_update_seats, format: :json,
                                 params: { venue_id: venue.id, id: seat_map.id,
                                           seats: [{ op: 'update', id: seat.id, origin_x: 500 }] }

        expect(response).to be_successful
      end

      it 'allows geometry and zone updates on a sold seat' do
        sold_seat = seat_map.seats.first
        sold!(sold_seat)

        post :bulk_update_seats, format: :json,
                                 params: { venue_id: venue.id, id: seat_map.id,
                                           seats: [{ op: 'update', id: sold_seat.id, origin_x: 500, zone: 'C' }] }

        expect(response).to be_successful
        expect(sold_seat.reload.origin_x).to eq(500)
        expect(sold_seat.zone).to eq('C')
      end

      it 'deletes an unused seat' do
        seat = seat_map.seats.last
        post :bulk_update_seats, format: :json,
                                 params: { venue_id: venue.id, id: seat_map.id,
                                           seats: [{ op: 'delete', id: seat.id }] }

        expect(response).to be_successful
        expect(Seat.find_by(id: seat.id)).to be_nil
      end

      it 'refuses to delete a sold seat and rolls back the whole batch' do
        sold_seat = seat_map.seats.first
        other = seat_map.seats.last
        sold!(sold_seat)

        post :bulk_update_seats, format: :json,
                                 params: { venue_id: venue.id, id: seat_map.id,
                                           seats: [
                                             { op: 'update', id: other.id, origin_x: 777 },
                                             { op: 'delete', id: sold_seat.id }
                                           ] }

        expect(response).to have_http_status(:unprocessable_entity)
        expect(response.parsed_body['message']).to include(sold_seat.location)
        expect(Seat.find_by(id: sold_seat.id)).to be_present
        expect(other.reload.origin_x).not_to eq(777) # batch rolled back
      end

      it 'rejects a duplicate location with a validation error' do
        existing = seat_map.seats.first
        post :bulk_update_seats, format: :json,
                                 params: { venue_id: venue.id, id: seat_map.id,
                                           seats: [{ op: 'create', client_id: 'new-1', location: existing.location,
                                                     row: existing.row, seat_number: 99, origin_x: 1, origin_y: 1,
                                                     width: 8, height: 8 }] }

        expect(response).to have_http_status(:unprocessable_entity)
        expect(response.parsed_body['status']).to eq('error')
      end

      describe 'features and block codes' do
        # JSON body, as the editor sends it, so a null stays null.
        def bulk_save(ops)
          post :bulk_update_seats, as: :json, params: { venue_id: venue.id, id: seat_map.id, seats: ops }
        end

        def tag(seat, feature, block_code)
          seat.update!(feature: feature, block_code: block_code)
        end

        it 'sets the feature and an upcased block code' do
          seat = seat_map.seats.first
          bulk_save([{ op: 'update', id: seat.id, feature: 'wheelchair', block_code: 'w1' }])

          expect(response).to have_http_status(:ok)
          seat.reload
          expect([seat.feature, seat.block_code]).to eq(%w[wheelchair W1])
        end

        it 'clears the feature and block code when sent as null' do
          seat = seat_map.seats.first
          tag(seat, 'wheelchair', 'W1')
          bulk_save([{ op: 'update', id: seat.id, feature: nil, block_code: nil }])

          expect(response).to have_http_status(:ok)
          seat.reload
          expect([seat.feature, seat.block_code]).to eq([nil, nil])
        end

        it 'clears the feature and block code when sent blank' do
          seat = seat_map.seats.first
          tag(seat, 'wheelchair', 'W1')
          bulk_save([{ op: 'update', id: seat.id, feature: '', block_code: '' }])

          expect(response).to have_http_status(:ok)
          seat.reload
          expect([seat.feature, seat.block_code]).to eq([nil, nil])
        end

        it 'clears only the block code when only that key is sent null' do
          seat = seat_map.seats.first
          tag(seat, 'wheelchair', 'W1')
          bulk_save([{ op: 'update', id: seat.id, block_code: nil }])

          expect(response).to have_http_status(:ok)
          seat.reload
          expect([seat.feature, seat.block_code]).to eq(['wheelchair', nil])
        end

        it 'clears only the feature when only that key is sent blank' do
          seat = seat_map.seats.first
          tag(seat, 'wheelchair', 'W1')
          bulk_save([{ op: 'update', id: seat.id, feature: '' }])

          expect(response).to have_http_status(:ok)
          seat.reload
          expect([seat.feature, seat.block_code]).to eq([nil, 'W1'])
        end

        it 'leaves the feature and block code alone when the keys are omitted' do
          seat = seat_map.seats.first
          tag(seat, 'wheelchair', 'W1')
          bulk_save([{ op: 'update', id: seat.id, origin_x: 321 }])

          expect(response).to have_http_status(:ok)
          seat.reload
          expect([seat.origin_x, seat.feature, seat.block_code]).to eq([321, 'wheelchair', 'W1'])
        end

        it 'still leaves other attributes alone when sent as null' do
          seat = seat_map.seats.first
          seat.update!(zone: 'B')
          origin_x = seat.origin_x
          bulk_save([{ op: 'update', id: seat.id, zone: nil, origin_x: nil, origin_y: 5 }])

          expect(response).to have_http_status(:ok)
          seat.reload
          expect([seat.zone, seat.origin_x, seat.origin_y]).to eq(['B', origin_x, 5])
        end

        it 'persists the feature and block code of a created seat' do
          bulk_save([{ op: 'create', client_id: 'new-1', location: 'ZZ1', row: 'ZZ', seat_number: 1,
                       origin_x: 10, origin_y: 20, width: 8, height: 8, feature: 'removable', block_code: 'b2' }])

          expect(response).to have_http_status(:ok)
          seat = seat_map.seats.find_by!(location: 'ZZ1')
          expect([seat.feature, seat.block_code]).to eq(%w[removable B2])
        end

        it 'refuses an overflow seat in a block with no wheelchair seat and rolls back the whole batch' do
          overflow_seat, other = seat_map.seats.order(:id).first(2)
          other_x = other.origin_x
          bulk_save([
                      { op: 'update', id: other.id, origin_x: 777 },
                      { op: 'update', id: overflow_seat.id, feature: 'overflow', block_code: 'W1' }
                    ])

          expect(response).to have_http_status(:unprocessable_entity)
          expect(response.parsed_body).to eq(
            'status' => 'error',
            'message' => 'Block W1 has an overflow seat but no wheelchair or removable seat.'
          )
          overflow_seat.reload
          expect([overflow_seat.feature, overflow_seat.block_code]).to eq([nil, nil])
          expect(other.reload.origin_x).to eq(other_x)
        end

        it 'refuses to clear the wheelchair seat an overflow seat in its block depends on' do
          wheelchair_seat, overflow_seat = seat_map.seats.order(:id).first(2)
          tag(wheelchair_seat, 'wheelchair', 'W1')
          tag(overflow_seat, 'overflow', 'W1')
          bulk_save([{ op: 'update', id: wheelchair_seat.id, feature: nil }])

          expect(response).to have_http_status(:unprocessable_entity)
          expect(response.parsed_body['message']).to include('Block W1')
          expect(wheelchair_seat.reload.feature).to eq('wheelchair')
        end

        [%w[wheelchair overflow], %w[overflow wheelchair]].each do |first, second|
          it "accepts a wheelchair and an overflow seat tagged into one block together (#{first} first)" do
            seats = seat_map.seats.order(:id).first(2)
            bulk_save([
                        { op: 'update', id: seats[0].id, feature: first, block_code: 'W1' },
                        { op: 'update', id: seats[1].id, feature: second, block_code: 'W1' }
                      ])

            expect(response).to have_http_status(:ok)
            expect(seats.map { |s| s.reload.feature }).to eq([first, second])
            expect(seats.map(&:block_code)).to eq(%w[W1 W1])
          end
        end

        it 'rejects an unknown feature through the error response' do
          seat, other = seat_map.seats.order(:id).first(2)
          other_x = other.origin_x
          bulk_save([
                      { op: 'update', id: other.id, origin_x: 777 },
                      { op: 'update', id: seat.id, feature: 'balcony' }
                    ])

          expect(response).to have_http_status(:unprocessable_entity)
          expect(response.parsed_body['status']).to eq('error')
          expect(response.parsed_body['message']).to include('Feature must be one of')
          expect(seat.reload.feature).to be_nil
          expect(other.reload.origin_x).to eq(other_x)
        end

        it 'rejects an overflow seat with no block code through the error response' do
          seat = seat_map.seats.first
          bulk_save([{ op: 'update', id: seat.id, feature: 'overflow' }])

          expect(response).to have_http_status(:unprocessable_entity)
          expect(response.parsed_body['message']).to include('is required on an overflow seat')
          expect(seat.reload.feature).to be_nil
        end
      end
    end
  end
end
