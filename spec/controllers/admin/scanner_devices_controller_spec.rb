require 'rails_helper'

RSpec.describe Admin::ScannerDevicesController, type: :controller do
  render_views

  let(:admin_user)      { FactoryBot.create(:admin_user) }
  let(:box_office_user) { FactoryBot.create(:user, is_box_office_user: true) }
  let(:theater_user)    { FactoryBot.create(:user) }

  let(:device) { FactoryBot.create(:scanner_device, name: 'North door') }

  # A device whose phone holds a working token. Returns [device, raw_token].
  def paired_device(name: 'Paired phone')
    created = FactoryBot.create(:scanner_device, name: name)
    ScannerDevice.pair!(created.issue_pairing_code!)
  end

  # Captures every raw pairing code the controller issues.
  def capture_pairing_codes
    @codes = []
    allow_any_instance_of(ScannerDevice).to(
      receive(:issue_pairing_code!).and_wrap_original { |m, *args| m.call(*args).tap { |code| @codes << code } }
    )
  end

  # Captures the text the pairing QR encodes.
  def capture_qr_text
    @qr_texts = []
    allow(DigitalTicket::QrCode).to receive(:new).and_wrap_original do |m, text, *rest|
      @qr_texts << text
      m.call(text, *rest)
    end
  end

  shared_examples 'denied to a user who is not box office staff' do
    it 'denies the index' do
      get :index
      expect(response).to redirect_to(root_path)
    end

    it 'denies creating a device' do
      expect { post :create, params: { scanner_device: { name: 'Sneaky' } } }.not_to change(ScannerDevice, :count)
      expect(response).to redirect_to(root_path)
    end

    it 'denies pairing a device' do
      device
      expect_any_instance_of(ScannerDevice).not_to receive(:issue_pairing_code!)
      post :pair, params: { id: device.id }
      expect(response).to redirect_to(root_path)
    end

    it 'denies revoking a device' do
      post :revoke, params: { id: device.id }
      expect(response).to redirect_to(root_path)
      expect(device.reload).not_to be_revoked
    end
  end

  # Box office staff pair and revoke usher phones (Options > Building).
  describe 'as a box office user' do
    before { allow(controller).to receive(:current_user).and_return(box_office_user) }

    it 'lists the devices' do
      device

      get :index

      expect(response).to have_http_status(:ok)
      expect(Nokogiri::HTML(response.body).css('table.scanner-devices tbody tr').text).to include('North door')
    end

    it 'shows a device' do
      get :show, params: { id: device.id }

      expect(response).to have_http_status(:ok)
    end

    it 'creates a device, recording them as its creator, and renders its pairing QR' do
      expect { post :create, params: { scanner_device: { name: 'Lobby phone' } } }
        .to change(ScannerDevice, :count).by(1)

      expect(response).to have_http_status(:ok)
      expect(Nokogiri::HTML(response.body).at_css('img.scanner-pairing__qr')).to be_present
      created = ScannerDevice.find_by!(name: 'Lobby phone')
      expect(created.created_by).to eq(box_office_user)
      expect(created).to be_awaiting_pairing
    end

    it 'pairs a device' do
      post :pair, params: { id: device.id }

      expect(response).to have_http_status(:ok)
      expect(device.reload).to be_awaiting_pairing
    end

    it 'revokes a device so its token stops working' do
      paired, token = paired_device

      post :revoke, params: { id: paired.id }

      expect(response).to redirect_to(admin_scanner_device_path(paired))
      expect(paired.reload).to be_revoked
      expect(ScannerDevice.authenticate(token)).to be_nil
    end
  end

  describe 'as a theater user' do
    before { allow(controller).to receive(:current_user).and_return(theater_user) }

    it_behaves_like 'denied to a user who is not box office staff'
  end

  describe 'when not logged in' do
    before { allow(controller).to receive(:current_user).and_return(nil) }

    it 'sends the index to the login page' do
      get :index
      expect(response).to redirect_to(login_path)
    end

    it 'sends create to the login page without creating a device' do
      expect { post :create, params: { scanner_device: { name: 'Sneaky' } } }.not_to change(ScannerDevice, :count)
      expect(response).to redirect_to(login_path)
    end
  end

  describe 'as an admin' do
    before { allow(controller).to receive(:current_user).and_return(admin_user) }

    describe 'GET #index' do
      it 'lists devices with their state and scans today, revoked last' do
        travel_to(Time.zone.local(2026, 12, 11, 12)) do
          revoked = FactoryBot.create(:scanner_device, name: 'Aardvark phone')
          revoked.revoke!
          paired, = paired_device(name: 'Lobby phone')
          waiting = FactoryBot.create(:scanner_device, name: 'Box office phone')
          waiting.issue_pairing_code!
          FactoryBot.create(:ticket_scan, scanner_device: paired, scanned_at: 1.hour.ago)
          FactoryBot.create(:ticket_scan, scanner_device: paired, scanned_at: 2.hours.ago)
          FactoryBot.create(:ticket_scan, scanner_device: paired, scanned_at: 1.day.ago)

          get :index

          expect(response).to have_http_status(:ok)
          rows = Nokogiri::HTML(response.body).css('table.scanner-devices tbody tr')
          cells = rows.map { |row| row.css('td').first(4).map { |cell| cell.text.squish } }
          expect(cells.map(&:first)).to eq(['Box office phone', 'Lobby phone', 'Aardvark phone'])
          expect(cells[0][1]).to start_with('Awaiting pairing')
          expect(cells[1][1]).to eq('Paired')
          expect(cells[2][1]).to eq('Revoked')
          expect(cells.pluck(3)).to eq(%w[0 2 0])
        end
      end
    end

    describe 'POST #create' do
      before do
        capture_pairing_codes
        capture_qr_text
      end

      it 'creates the device and renders its one-time pairing QR' do
        expect { post :create, params: { scanner_device: { name: 'Lobby phone' } } }
          .to change(ScannerDevice, :count).by(1)

        expect(response).to have_http_status(:ok)
        expect(response.headers['Cache-Control']).to include('no-store')
        img = Nokogiri::HTML(response.body).at_css('img.scanner-pairing__qr')
        expect(img['src']).to start_with('data:image/jpeg;base64,')

        created = ScannerDevice.find_by!(name: 'Lobby phone')
        expect(created.created_by).to eq(admin_user)
        expect(created).to be_awaiting_pairing
      end

      it 'never puts the raw pairing code in the body, flash or session' do
        post :create, params: { scanner_device: { name: 'Lobby phone' } }

        expect(@codes.size).to eq(1)
        code = @codes.first
        expect(response.body).not_to include(code)
        expect(flash.to_hash.to_s).not_to include(code)
        expect(session.to_hash.to_s).not_to include(code)
      end

      it 'encodes a versioned JSON payload with the API URL and a code that pairs' do
        post :create, params: { scanner_device: { name: 'Lobby phone' } }

        expect(@qr_texts.size).to eq(1)
        payload = JSON.parse(@qr_texts.first)
        expect(payload['v']).to eq(1)
        expect(payload['server']).to eq(DigitalTicket.scanner_api_url)
        expect(payload['pairing_token']).to eq(@codes.first)

        paired, token = ScannerDevice.pair!(payload['pairing_token'])
        expect(paired).to eq(ScannerDevice.find_by!(name: 'Lobby phone'))
        expect(ScannerDevice.authenticate(token)).to eq(paired)
      end

      it 're-renders the form with 422 and creates nothing when the name is blank' do
        expect { post :create, params: { scanner_device: { name: '' } } }.not_to change(ScannerDevice, :count)

        expect(response).to have_http_status(:unprocessable_entity)
        expect(Nokogiri::HTML(response.body).at_css('input[name="scanner_device[name]"]')).to be_present
        expect(@codes).to be_empty
      end
    end

    describe 'POST #pair' do
      it 'issues a new code on a paired device and unpairs the old phone' do
        capture_pairing_codes
        paired, old_token = paired_device
        expect(ScannerDevice.authenticate(old_token)).to eq(paired)
        @codes.clear

        post :pair, params: { id: paired.id }

        expect(response).to have_http_status(:ok)
        expect(response.headers['Cache-Control']).to include('no-store')
        expect(Nokogiri::HTML(response.body).at_css('img.scanner-pairing__qr')['src'])
          .to start_with('data:image/jpeg;base64,')
        expect(@codes.size).to eq(1)
        expect(ScannerDevice.authenticate(old_token)).to be_nil
        expect(paired.reload).to be_awaiting_pairing
      end

      it 'refuses a revoked device with an alert and issues no code' do
        device.revoke!
        expect_any_instance_of(ScannerDevice).not_to receive(:issue_pairing_code!)

        post :pair, params: { id: device.id }

        expect(response).to redirect_to(admin_scanner_device_path(device))
        expect(flash[:alert]).to be_present
        expect(device.reload).to be_revoked
        expect(device.pairing_code_digest).to be_nil
      end
    end

    describe 'POST #revoke' do
      it 'revokes the device so its token stops working' do
        paired, token = paired_device

        post :revoke, params: { id: paired.id }

        expect(response).to redirect_to(admin_scanner_device_path(paired))
        expect(flash[:notice]).to include('Paired phone')
        expect(paired.reload).to be_revoked
        expect(ScannerDevice.authenticate(token)).to be_nil
      end

      it 'is harmless the second time' do
        device.revoke!
        revoked_at = device.reload.revoked_at

        post :revoke, params: { id: device.id }

        expect(response).to redirect_to(admin_scanner_device_path(device))
        expect(device.reload).to be_revoked
        expect(device.revoked_at).to eq(revoked_at)
      end
    end

    describe 'GET #show' do
      it 'lists the recent scans with a link to the order, and a scan with no order' do
        order = FactoryBot.create(:ticket_order, :for_a_single_ticket, :paid_with_cash)
        FactoryBot.create(:ticket_scan, scanner_device: device, order: order, scanned_at: 1.minute.ago)
        FactoryBot.create(:ticket_scan, scanner_device: device, order: nil, result: TicketScan::NOT_VALID,
                                        scanned_at: 2.minutes.ago)

        get :show, params: { id: device.id }

        expect(response).to have_http_status(:ok)
        rows = Nokogiri::HTML(response.body).css('table.scanner-scans tbody tr')
        expect(rows.size).to eq(2)
        expect(rows[0].at_css("a[href='#{admin_ticket_order_path(order)}']")).to be_present
        expect(rows[1].text).to include('Not valid')
        expect(rows[1].css('a')).to be_empty
      end
    end

    describe 'the pretend time warning' do
      let(:pretend) { Time.zone.local(2027, 2, 17, 13, 0) }
      let(:warning_text) { 'Scanner clock is set to 02/17/2027 1:00PM (development setting).' }

      def warning
        Nokogiri::HTML(response.body).css('.callout.warning').find do |callout|
          callout.text.include?('Scanner clock is set to')
        end
      end

      context 'when a pretend time is set' do
        before { allow(DigitalTicket).to receive(:pretend_time).and_return(pretend) }

        it 'warns on the index with the date and time' do
          get :index

          expect(warning).to be_present
          expect(warning.text.squish).to include(warning_text)
        end

        it 'warns on the pairing page with the date and time' do
          post :pair, params: { id: device.id }

          expect(response).to have_http_status(:ok)
          expect(warning).to be_present
          expect(warning.text.squish).to include(warning_text)
        end

        it 'warns on the pairing page shown after creating a device' do
          post :create, params: { scanner_device: { name: 'Lobby phone' } }

          expect(warning.text.squish).to include(warning_text)
        end
      end

      context 'when no pretend time is set' do
        it 'does not warn on the index' do
          get :index

          expect(response.body).not_to include('Scanner clock is set to')
        end

        it 'does not warn on the pairing page' do
          post :pair, params: { id: device.id }

          expect(response).to have_http_status(:ok)
          expect(response.body).not_to include('Scanner clock is set to')
        end
      end
    end

    describe 'routes' do
      it 'has no destroy route' do
        expect { delete :destroy, params: { id: device.id } }.to raise_error(ActionController::UrlGenerationError)
      end

      it 'has no update route' do
        expect { patch :update, params: { id: device.id, scanner_device: { name: 'x' } } }
          .to raise_error(ActionController::UrlGenerationError)
      end
    end
  end
end
