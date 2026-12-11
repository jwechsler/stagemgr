require 'rails_helper'

# No QR decoder is in the bundle, so the image is checked structurally rather
# than decoded back to its text.
RSpec.describe DigitalTicket::QrCode do
  let(:url) { 'https://example.com/tickets/t/abc123' }
  let(:qr_code) { described_class.new(url) }
  let(:image) { Vips::Image.new_from_buffer(qr_code.jpeg, '') }

  describe '#jpeg' do
    it 'returns JPEG bytes' do
      expect(qr_code.jpeg.byteslice(0, 2).bytes).to eq([0xFF, 0xD8])
    end

    it 'is a 600 by 600 image' do
      expect([image.width, image.height]).to eq([described_class::SIZE_PX, described_class::SIZE_PX])
    end

    it 'leaves the corner white for the quiet zone' do
      expect(image.getpoint(0, 0).first).to be > 240
      expect(image.getpoint(image.width - 1, image.height - 1).first).to be > 240
    end

    it 'contains both black and white pixels' do
      grey = image.colourspace(:b_w)

      expect(grey.min).to be < 16
      expect(grey.max).to be > 240
    end

    it 'gives different bytes for different text' do
      expect(described_class.new('https://example.com/tickets/t/other').jpeg).not_to eq(qr_code.jpeg)
    end
  end

  describe '#data_uri' do
    it 'is a base64 JPEG data URI of the same bytes' do
      prefix = 'data:image/jpeg;base64,'

      expect(qr_code.data_uri).to start_with(prefix)
      expect(Base64.strict_decode64(qr_code.data_uri.delete_prefix(prefix))).to eq(qr_code.jpeg)
    end
  end

  describe '.new' do
    it 'raises ArgumentError for blank text' do
      expect { described_class.new('  ') }.to raise_error(ArgumentError)
      expect { described_class.new(nil) }.to raise_error(ArgumentError)
    end
  end
end
