# frozen_string_literal: true

# An usher's phone, paired with the scanner API. Its secrets (the one-time
# pairing code and the device token) are never stored: only their SHA-256
# digests, so a database copy holds nothing that can scan a ticket.
class ScannerDevice < ApplicationRecord
  # Random bytes in a pairing code and in a device token.
  PAIRING_CODE_BYTES = 9
  TOKEN_BYTES = 32
  # How long a pairing code may be used after it is issued.
  PAIRING_WINDOW = 15.minutes
  # last_seen_at is written at most this often, so every scan does not
  # update the row.
  SEEN_RESOLUTION = 1.minute

  has_many :ticket_scans, inverse_of: :scanner_device
  belongs_to :created_by, class_name: 'User', optional: true
  # The one venue this device admits tickets for; nil admits every venue.
  belongs_to :venue, optional: true

  validates :name, presence: true

  def self.digest(secret)
    Digest::SHA256.hexdigest(secret.to_s)
  end

  # Exchanges a pairing code for a device token. Returns [device, raw_token],
  # or nil when no unrevoked device holds that unexpired code. The pairing
  # fields are cleared by a conditional update, so a code pairs exactly one
  # phone even when two requests race.
  def self.pair!(code)
    return nil if code.blank?

    device = find_by(pairing_code_digest: digest(code), revoked_at: nil)
    return nil unless device&.awaiting_pairing?

    raw_token = SecureRandom.urlsafe_base64(TOKEN_BYTES)
    claimed = where(id: device.id, pairing_code_digest: device.pairing_code_digest, revoked_at: nil)
              .where('pairing_expires_at > ?', Time.current)
              .update_all(token_digest: digest(raw_token), pairing_code_digest: nil,
                          pairing_expires_at: nil, updated_at: Time.current)
    return nil unless claimed == 1

    [device.reload, raw_token]
  end

  # The unrevoked device holding +token+, or nil.
  def self.authenticate(token)
    return nil if token.blank?

    find_by(token_digest: digest(token), revoked_at: nil)
  end

  # Issues a new pairing code and returns it. Re-pairing replaces the old
  # phone: its token stops working at once.
  def issue_pairing_code!
    code = SecureRandom.urlsafe_base64(PAIRING_CODE_BYTES)
    update!(pairing_code_digest: self.class.digest(code),
            pairing_expires_at: PAIRING_WINDOW.from_now,
            token_digest: nil)
    code
  end

  def revoke!
    update!(revoked_at: Time.current, token_digest: nil, pairing_code_digest: nil, pairing_expires_at: nil)
  end

  # True when this device admits tickets for productions at +venue+: always
  # when the device has no venue, otherwise only for its own venue.
  def admits_venue?(venue)
    venue_id.nil? || venue_id == venue&.id
  end

  def revoked?
    revoked_at.present?
  end

  def paired?
    token_digest.present? && !revoked?
  end

  def awaiting_pairing?
    pairing_code_digest.present? && pairing_expires_at.present? &&
      pairing_expires_at > Time.current && !revoked?
  end

  # Records that the phone was heard from, at most once per SEEN_RESOLUTION.
  def seen!(at = Time.current)
    return if last_seen_at.present? && last_seen_at > at - SEEN_RESOLUTION

    update_column(:last_seen_at, at)
  end
end
