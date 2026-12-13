require 'rails_helper'

# The public order confirmation page tells the patron where their tickets wait.
# For a performance in a building other than the house's own, that is the away
# location and its address, never the house's.
RSpec.describe 'ticket_orders/show', type: :view do
  let!(:home) { FactoryBot.create(:location, name: 'Home Building', home: true) }
  let(:annex) do
    FactoryBot.create(:location, name: 'Annex Hall', street_address: '5 Far St', city_state_zip: 'Elsewhere, IL 60000',
                                 pickup_window_text: 'one hour before curtain')
  end
  let(:order) { FactoryBot.create(:ticket_order, :for_a_single_ticket, :paid_with_cash) }

  def text
    CGI.unescapeHTML(rendered.gsub(/<[^>]*>/, ' ')).squish
  end

  def render_show
    assign(:ticket_order, order)
    view.lookup_context.prefixes = ['ticket_orders']
    render template: 'ticket_orders/show'
  end

  it 'sends the patron to the away location and its address' do
    order.performance.production.update_column(:venue_id, FactoryBot.create(:venue, location: annex).id)
    order.reload

    render_show

    expect(text).to include(
      'available for pickup under your name at the box office at Annex Hall, 5 Far St, Elsewhere, IL 60000 ' \
      'one hour before curtain.'
    )
    expect(text).not_to include('1 EXAMPLE ST')
    expect(text).not_to include('PICKUPWINDOW.TEST')
  end

  it 'sends the patron to our box office at the house address at home' do
    order.performance.production.update_column(:venue_id, FactoryBot.create(:venue, location: home).id)
    order.reload

    render_show

    expect(text).to include(
      'available for pickup under your name at our box office at 1 EXAMPLE ST, TESTCITY, IL 60657 PICKUPWINDOW.TEST.'
    )
  end

  # A digital order's ticket is the QR code in its confirmation email, so the
  # page sends the patron to that email instead of the box office.
  describe 'delivery' do
    let(:venue) { FactoryBot.create(:venue, location: home) }
    let(:address) { FactoryBot.create(:address, email: 'digital@example.com') }
    let(:digital_sentence) { 'Your digital ticket has been emailed to digital@example.com.' }

    before do
      FactoryBot.create(:visit_block, :digital_ticket, location: home, venues: [venue], title: 'At the Door')
      order.performance.production.update_column(:venue_id, venue.id)
      order.update_columns(address_id: address.id)
    end

    it 'tells a digital order the ticket was emailed, not held for pickup' do
      order.reload
      order.update!(digital_ticket: true)
      expect(order.reload.digital_ticket).to be true

      render_show

      expect(text).to include(digital_sentence)
      expect(text).not_to include('available for pickup')
    end

    it 'tells a pickup order where to collect the tickets, with no digital sentence' do
      order.reload
      expect(order.digital_ticket).to be false

      render_show

      expect(text).to include('available for pickup under your name at our box office')
      expect(text).not_to include('Your digital ticket')
    end
  end
end
