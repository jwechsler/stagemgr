# frozen_string_literal: true

require 'base64'

module DigitalTicket
  # A QR code for +text+ (a ticket URL) as JPEG bytes: black modules on white
  # with the standard quiet zone, each module scaled by a whole number of
  # pixels with no smoothing so the edges stay crisp for a phone camera.
  #
  #   DigitalTicket::QrCode.new(url).jpeg     # bytes for an inline attachment
  #   DigitalTicket::QrCode.new(url).data_uri # for a browser preview
  class QrCode
    # Output edge in pixels; the code is scaled to the largest whole multiple
    # of its module count that fits, then centred on white.
    SIZE_PX = 600
    QUIET_ZONE_MODULES = 4
    JPEG_QUALITY = 90
    # Medium error correction (about 15% of the code may be damaged).
    ERROR_CORRECTION = :m
    BLACK = 0
    WHITE = 255

    def initialize(text)
      raise ArgumentError, 'QR code text is blank' if text.to_s.strip.empty?

      @text = text.to_s
    end

    def jpeg
      @jpeg ||= image.write_to_buffer('.jpg', Q: JPEG_QUALITY)
    end

    def data_uri
      "data:image/jpeg;base64,#{Base64.strict_encode64(jpeg)}"
    end

    private

    def image
      side = modules.size + (2 * QUIET_ZONE_MODULES)
      scale = [SIZE_PX / side, 1].max
      bitmap = Vips::Image.new_from_memory(pixels(side), side, side, 1, :uchar)
      bitmap.zoom(scale, scale) # nearest-neighbour replication
            .then { |img| pad_to_size(img) }
            .copy(interpretation: :b_w)
            .colourspace(:srgb)
    end

    # Row-major bytes, quiet zone included.
    def pixels(side)
      blank_row = Array.new(side, WHITE)
      margin = Array.new(QUIET_ZONE_MODULES) { blank_row }
      edge = Array.new(QUIET_ZONE_MODULES, WHITE)
      rows = modules.map { |row| edge + row.map { |dark| dark ? BLACK : WHITE } + edge }
      (margin + rows + margin).flatten.pack('C*')
    end

    # A code too dense to reach SIZE_PX at one pixel per module stays as is.
    def pad_to_size(img)
      return img if img.width >= SIZE_PX

      img.gravity(:centre, SIZE_PX, SIZE_PX, extend: :background, background: [WHITE])
    end

    def modules
      @modules ||= RQRCodeCore::QRCode.new(@text, level: ERROR_CORRECTION).modules
    end
  end
end
