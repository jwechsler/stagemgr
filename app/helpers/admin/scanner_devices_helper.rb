# frozen_string_literal: true

# Display helpers for Admin > Scanner devices.
module Admin::ScannerDevicesHelper
  # The device's pairing state as one short phrase.
  def scanner_device_state(device)
    if device.revoked?
      'Revoked'
    elsif device.paired?
      'Paired'
    elsif device.awaiting_pairing?
      "Awaiting pairing until #{device.pairing_expires_at.to_formatted_s(:hour_min).strip}"
    else
      'Not paired'
    end
  end

  # The one venue whose tickets the device admits, or every venue.
  def scanner_device_venue(device)
    device.venue ? device.venue.name : 'All venues'
  end

  # A timestamp in the house short format, or a dash when absent.
  def scanner_device_time(time)
    time ? time.to_formatted_s(:short_date_and_time) : '—'
  end
end
