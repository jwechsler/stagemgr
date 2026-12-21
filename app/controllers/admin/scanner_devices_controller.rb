# frozen_string_literal: true

# Usher phones that scan digital tickets at the door. An administrator adds a
# device and the response shows a one-time pairing QR the scanner app reads.
# Devices are never destroyed: their scans are the door's audit trail.
class Admin::ScannerDevicesController < Admin::ApplicationController
  # Scans listed on a device's page, newest first.
  RECENT_SCANS_LIMIT = 50
  # Version of the pairing QR's JSON payload, read by the scanner app.
  PAIRING_PAYLOAD_VERSION = 1

  load_and_authorize_resource
  before_action :refuse_revoked, only: %i[edit update]

  def index
    @scanner_devices = @scanner_devices.includes(:venue).order(Arel.sql('revoked_at IS NOT NULL'), :name)
    @scans_today = TicketScan.where(scanner_device_id: @scanner_devices.map(&:id),
                                    scanned_at: Time.current.all_day)
                             .group(:scanner_device_id).count
  end

  def show
    @recent_scans = @scanner_device.ticket_scans.includes(:order)
                                   .order(scanned_at: :desc).limit(RECENT_SCANS_LIMIT)
  end

  def new; end

  def edit; end

  def create
    @scanner_device.created_by = current_user
    if @scanner_device.save
      render_pairing
    else
      render action: 'new', status: :unprocessable_entity
    end
  end

  # Renames the device or moves it to another venue. The phone stays paired:
  # it picks up a changed venue the next time it refreshes its door list.
  def update
    if @scanner_device.update(scanner_device_params)
      redirect_to admin_scanner_device_path(@scanner_device), notice: "#{@scanner_device.name} was saved."
    else
      render action: 'edit', status: :unprocessable_entity
    end
  end

  # Issues a new pairing code, which unpairs the current phone at once.
  def pair
    if @scanner_device.revoked?
      return redirect_to admin_scanner_device_path(@scanner_device),
                         alert: 'A revoked device cannot be paired again.'
    end

    render_pairing
  end

  def revoke
    @scanner_device.revoke! unless @scanner_device.revoked?
    redirect_to admin_scanner_device_path(@scanner_device),
                notice: "#{@scanner_device.name} was revoked. Its phone can no longer scan."
  end

  private

  def refuse_revoked
    return unless @scanner_device.revoked?

    redirect_to admin_scanner_device_path(@scanner_device), alert: 'A revoked device cannot be edited.'
  end

  # Renders the pairing page for a freshly issued code. The raw code lives only
  # in this method's local variable and the QR image built from it: it is never
  # stored, flashed or put in a URL, and the response is marked no-store.
  def render_pairing
    pairing_code = @scanner_device.issue_pairing_code!
    @pairing_qr = DigitalTicket::QrCode.new(pairing_payload(pairing_code)).data_uri
    no_store
    render action: 'pairing'
  end

  def pairing_payload(pairing_code)
    { v: PAIRING_PAYLOAD_VERSION, server: DigitalTicket.scanner_api_url, pairing_token: pairing_code }.to_json
  end

  def scanner_device_params
    params.require(:scanner_device).permit(:name, :venue_id)
  end
end
