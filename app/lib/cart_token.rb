# The cart token a seat-map page carries: a cart's uuid, signed for use with
# seat requests and good for LIFETIME. The page's scripts send it back beside
# the uuid (order_uuid) on every seat request.
class CartToken
  PURPOSE = :seat_requests
  LIFETIME = 24.hours

  class << self
    # The signed token for a cart uuid; nil when there is no uuid.
    def issue(uuid)
      return nil if uuid.blank?

      verifier.generate(uuid.to_s, purpose: PURPOSE, expires_in: LIFETIME)
    end

    # :missing when no token was sent; :valid when it was issued for this uuid
    # and has not expired; :invalid otherwise. Never raises.
    def status(token, uuid)
      return :missing if token.blank?
      return :invalid unless token.is_a?(String) && uuid.present?

      verifier.verified(token, purpose: PURPOSE) == uuid ? :valid : :invalid
    rescue StandardError
      :invalid
    end

    private

    def verifier
      Rails.application.message_verifier(:cart_token)
    end
  end
end
