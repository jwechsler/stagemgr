require 'rails_helper'

RSpec.describe LocationEmailPreview, type: :service do
  # Theater.default_theater supplies the sample order's house; created first, by name.
  let!(:house) { FactoryBot.create(:theater, name: 'House Theater') }
  let(:recipient_email) { 'staff@example.com' }

  # SampleOrderBuilder pays the sample order with CashPaymentType.first.
  before { FactoryBot.create(:cash_payment_type) }

  let!(:location) do
    FactoryBot.create(:location, name: 'Annex Hall', street_address: '200 Side St',
                                 city_state_zip: 'Springfield, IL 62702', pickup_point: 'front desk')
  end
  # Created out of name order, so "first by name" is not also "first by id".
  let!(:studio) { FactoryBot.create(:venue, name: 'Studio One', location: location) }
  let!(:stage) { FactoryBot.create(:venue, name: 'Stage Two', location: location) }
  let!(:parking_block) do
    FactoryBot.create(:visit_block, location: location, title: 'Parking at the Annex',
                                    body: 'Park in the **north lot**.')
  end
  let!(:studio_block) do
    FactoryBot.create(:visit_block, location: location, title: 'Studio bar',
                                    body: 'The studio bar opens early.', venues: [studio])
  end

  def preview(venue_id, kind)
    described_class.render(location, venue_id, kind, recipient_email)
  end

  def text(html)
    Nokogiri::HTML(html).text.squish
  end

  %w[confirmation reminder].each do |kind|
    describe "a #{kind} preview" do
      it "includes the location's visit heading and a block's rendered body" do
        html = preview(stage.id, kind)

        expect(text(html)).to include('About your visit to Annex Hall')
        expect(text(html)).to include('Parking at the Annex')
        expect(html).to include('Park in the <strong>north lot</strong>.')
      end

      it 'leaves out a block limited to another venue of the location' do
        expect(text(preview(stage.id, kind))).not_to include('The studio bar opens early.')
      end

      it 'includes a block limited to the chosen venue' do
        expect(text(preview(studio.id, kind))).to include('Studio bar', 'The studio bar opens early.')
      end
    end
  end

  it "uses the location's first venue by name without a venue id" do
    # Stage Two sorts before Studio One, so the Studio-only block is absent.
    html = preview(nil, 'confirmation')

    expect(text(html)).to include('About your visit to Annex Hall')
    expect(text(html)).not_to include('The studio bar opens early.')
  end

  it 'uses the first venue by name when that venue is the one with a limited block' do
    stage.update!(name: 'Zed Stage')

    expect(text(preview('', 'confirmation'))).to include('The studio bar opens early.')
  end

  it 'refuses a venue of another location' do
    foreign = FactoryBot.create(:venue, location: FactoryBot.create(:location, name: 'Elsewhere'))

    expect { preview(foreign.id, 'confirmation') }.to raise_error(ActiveRecord::RecordNotFound)
  end

  it 'raises an Error for a location with no venues' do
    bare = FactoryBot.create(:location, name: 'Bare Hall')

    expect { described_class.render(bare, nil, 'confirmation', recipient_email) }
      .to raise_error(LocationEmailPreview::Error, /Add a venue/)
  end

  it 'raises an Error when there is no default theater' do
    allow(Theater).to receive(:default_theater).and_return(nil)

    expect { preview(stage.id, 'confirmation') }.to raise_error(LocationEmailPreview::Error, /No default theater/)
  end

  it 'raises ArgumentError for an unknown kind' do
    expect { preview(stage.id, 'followup') }.to raise_error(ArgumentError, /unknown preview kind/)
    expect { preview(stage.id, nil) }.to raise_error(ArgumentError)
  end

  it 'delivers nothing and saves nothing' do
    counts = -> { [Order.count, Production.count, Performance.count, TicketClass.count] }
    before_counts = counts.call

    expect do
      preview(stage.id, 'confirmation')
      preview(stage.id, 'reminder')
    end.not_to(change { ActionMailer::Base.deliveries.size })

    expect(counts.call).to eq(before_counts)
  end

  describe 'a digital ticket preview' do
    let!(:digital_block) do
      FactoryBot.create(:visit_block, :digital_ticket, location: location, venues: [stage],
                                                       title: 'Your Ticket at the Door',
                                                       body: 'Show **this code** to the usher.')
    end

    def digital_preview(venue_id, kind)
      described_class.render(location, venue_id, kind, recipient_email, digital: true)
    end

    %w[confirmation reminder].each do |kind|
      it "shows the digital block and a data-URI QR code in the #{kind}" do
        html = digital_preview(stage.id, kind)
        images = Nokogiri::HTML(html).css('img').pluck('src')

        expect(text(html)).to include('Your Ticket at the Door', 'Show this code to the usher.')
        expect(images).to include(a_string_starting_with('data:image/jpeg;base64,'))
        expect(html).not_to include('cid:')
      end
    end

    it 'saves nothing and leaves the digital block as it was' do
      counts = -> { [Order.count, Production.count, Performance.count, TicketClass.count, VisitBlock.count] }
      before_counts = counts.call
      before_block = digital_block.reload.attributes

      digital_preview(stage.id, 'confirmation')
      digital_preview(stage.id, 'reminder')

      expect(counts.call).to eq(before_counts)
      expect(digital_block.reload.attributes).to eq(before_block)
      expect(digital_block.venues).to eq([stage])
    end

    it 'raises an Error for a venue without a digital ticket block' do
      expect { digital_preview(studio.id, 'confirmation') }
        .to raise_error(LocationEmailPreview::Error, /Studio One does not offer digital tickets/)
    end
  end
end
