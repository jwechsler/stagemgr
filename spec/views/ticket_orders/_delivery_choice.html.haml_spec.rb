require 'rails_helper'

# Digital ticket or box office pickup on the public checkout and box office
# entry forms. The order's own digital_ticket value is preselected; a
# pickup-only ticket class on the order (with a quantity) disables the digital
# choice and says why.
RSpec.describe 'ticket_orders/_delivery_choice', type: :view do
  let(:production) { FactoryBot.create(:production) }
  let(:performance) { FactoryBot.create(:performance, production: production, performance_date: Date.current + 7.days) }
  let(:regular) do
    FactoryBot.create(:ticket_class, production: production, class_code: 'DCREG', class_name: 'Regular')
  end
  let(:id_check) do
    FactoryBot.create(:ticket_class, production: production, class_code: 'DCIDC', class_name: 'Student',
                                     admission: 'physical_only')
  end
  let(:industry) do
    FactoryBot.create(:ticket_class, production: production, class_code: 'DCIND', class_name: 'Industry',
                                     admission: 'physical_only')
  end

  def order_with(digital:, lines: { regular => 2 })
    order = TicketOrder.new(performance: performance, digital_ticket: digital)
    lines.each { |tc, count| order.ticket_line_items.build(ticket_class: tc, ticket_count: count) }
    order
  end

  def render_for(order, box_office: false)
    builder = SimpleForm::FormBuilder.new(:ticket_order, order, view, {})
    render partial: 'ticket_orders/delivery_choice',
           locals: { order_form: builder, production: production, box_office: box_office }
    Capybara.string(rendered)
  end

  def digital_radio(page)
    page.find('input#ticket_order_digital_ticket_true', visible: :all)
  end

  def pickup_radio(page)
    page.find('input#ticket_order_digital_ticket_false', visible: :all)
  end

  def notice(page)
    page.find('.delivery-choice__pickup-notice', visible: :all)
  end

  describe 'wording' do
    it 'speaks to the buyer on the public form' do
      page = render_for(order_with(digital: true))

      expect(page).to have_css('legend', text: 'How would you like your tickets?')
      expect(page).to have_css('label[for="ticket_order_digital_ticket_true"]', text: 'Email me a digital ticket')
      expect(page).to have_css('label[for="ticket_order_digital_ticket_false"]', text: 'Pick up at the box office')
      expect(page).to have_text('Show the code on your phone at the door.')
    end

    it 'speaks to staff on the box office form' do
      page = render_for(order_with(digital: false), box_office: true)

      expect(page).to have_css('legend', text: 'Tickets')
      expect(page).to have_css('label[for="ticket_order_digital_ticket_true"]', text: 'Email a digital ticket')
      expect(page).to have_css('label[for="ticket_order_digital_ticket_false"]', text: 'Pickup at box office')
      expect(page).to have_text("Needs the patron's email address.")
    end
  end

  describe 'preselection' do
    it 'checks digital when the order is digital' do
      page = render_for(order_with(digital: true))

      expect(digital_radio(page)).to be_checked
      expect(pickup_radio(page)).not_to be_checked
      expect(digital_radio(page)).not_to be_disabled
    end

    it 'checks pickup when the order is not digital' do
      page = render_for(order_with(digital: false))

      expect(pickup_radio(page)).to be_checked
      expect(digital_radio(page)).not_to be_checked
    end

    it 'hides the pickup notice when nothing forces pickup' do
      page = render_for(order_with(digital: true))

      expect(notice(page)[:class]).to include('hide')
      expect(notice(page).text.squish).to be_empty
    end
  end

  describe 'with a pickup-only class on the order' do
    it 'disables digital, checks pickup and names the class' do
      page = render_for(order_with(digital: true, lines: { regular => 1, id_check => 1 }))

      expect(digital_radio(page)).to be_disabled
      expect(digital_radio(page)).not_to be_checked
      expect(pickup_radio(page)).to be_checked
      expect(notice(page)[:class]).not_to include('hide')
      expect(notice(page).text.squish).to eq(
        'Student tickets must be picked up at the box office, so this order cannot be a digital ticket.'
      )
    end

    it 'joins two pickup-only classes with "and"' do
      page = render_for(order_with(digital: true, lines: { id_check => 1, industry => 1 }))

      expect(notice(page).text.squish).to start_with('Student and Industry tickets must be picked up')
    end

    it 'does not force pickup for a pickup-only class with zero quantity' do
      page = render_for(order_with(digital: true, lines: { regular => 2, id_check => 0 }))

      expect(digital_radio(page)).not_to be_disabled
      expect(digital_radio(page)).to be_checked
      expect(notice(page)[:class]).to include('hide')
    end
  end

  it "maps the production's pickup-only class ids to names for the script" do
    regular
    id_check
    industry
    page = render_for(order_with(digital: true))

    data = JSON.parse(page.find('fieldset.delivery-choice')['data-pickup-only-classes'])
    expect(data).to eq(id_check.id.to_s => 'Student', industry.id.to_s => 'Industry')
  end

  it 'carries the notice suffix for the script' do
    page = render_for(order_with(digital: true))

    expect(notice(page)['data-suffix'])
      .to eq(' tickets must be picked up at the box office, so this order cannot be a digital ticket.')
  end
end
