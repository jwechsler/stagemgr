require 'rails_helper'
require Rails.root.join('spec/support/digital_ticket_orders')
require Rails.root.join('spec/support/authorization_stub')

# Characterization spec for the nested-params iteration in
# Admin::TicketOrdersController#set_ticket_classes_for_line_items. A rubocop
# autocorrect rewrote `.values.each` into `.each_value` on the
# ticket_line_items_attributes ActionController::Parameters. These are equivalent
# (each_value yields the converted nested Parameters); this pins that EVERY nested
# line-item entry is visited and reassigned by ticket_class_code.
RSpec.describe Admin::TicketOrdersController, type: :controller do
  describe '#ensure_splittable' do
    it 'redirects to show with an error when the order is not splittable' do
      order = double('order', splittable?: false, id: 42)
      controller.instance_variable_set(:@ticket_order, order)
      allow(controller).to receive(:redirect_to)

      controller.send(:ensure_splittable)

      expect(controller).to have_received(:redirect_to).with(action: 'show', id: 42)
      expect(controller.flash[:error]).to eq('This order cannot be split.')
    end

    it 'does nothing when the order is splittable' do
      order = double('order', splittable?: true, id: 42)
      controller.instance_variable_set(:@ticket_order, order)
      allow(controller).to receive(:redirect_to)

      controller.send(:ensure_splittable)

      expect(controller).not_to have_received(:redirect_to)
    end
  end

  describe '#set_ticket_classes_for_line_items' do
    it 'reassigns the ticket class for every nested line-item entry by code' do
      adult  = double('adult class', class_code: 'ADULT')
      senior = double('senior class', class_code: 'SENIOR')
      allocations = [
        double('adult allocation', ticket_class: adult, available?: true),
        double('senior allocation', ticket_class: senior, available?: true)
      ]
      performance = double('performance', ticket_class_allocations: allocations)

      tli1 = double('line item 1', id: 1)
      tli2 = double('line item 2', id: 2)
      allow(tli1).to receive(:ticket_class=)
      allow(tli2).to receive(:ticket_class=)
      # keep them out of the trailing "drop unmatched" sweep
      allow(tli1).to receive(:ticket_class).and_return(adult)
      allow(tli2).to receive(:ticket_class).and_return(senior)
      order = double('order', ticket_line_items: [tli1, tli2], performance: performance)

      params = ActionController::Parameters.new(
        ticket_order: {
          ticket_line_items_attributes: {
            '0' => { id: '1', ticket_class_code: 'ADULT' },
            '1' => { id: '2', ticket_class_code: 'SENIOR' }
          }
        }
      )
      allow(controller).to receive(:params).and_return(params)

      controller.send(:set_ticket_classes_for_line_items, order)

      expect(tli1).to have_received(:ticket_class=).with(adult)
      expect(tli2).to have_received(:ticket_class=).with(senior)
    end

    it 'destroys a persisted classless line item instead of orphaning its seat' do
      order = FactoryBot.create(:ticket_order, :for_a_single_ticket, :reserved_seating)
      seat = order.seats.first
      tli = order.ticket_line_items.first
      tli.update_columns(ticket_class_id: nil, seat_assignment_id: seat.id)
      order = TicketOrder.find(order.id)
      allow(controller).to receive(:params).and_return(
        ActionController::Parameters.new(ticket_order: { ticket_line_items_attributes: {} })
      )

      controller.send(:set_ticket_classes_for_line_items, order)

      expect(LineItem.exists?(tli.id)).to be(false)
      expect(LineItem.where(order_id: nil, seat_assignment_id: seat.id)).to be_empty
    end

    it 'is a no-op when there are no ticket_line_items_attributes' do
      order = double('order')
      allow(controller).to receive(:params).and_return(
        ActionController::Parameters.new(ticket_order: {})
      )

      expect { controller.send(:set_ticket_classes_for_line_items, order) }.not_to raise_error
    end
  end

  describe 'PATCH #finalize_split with a non-seat ticket on a reserved order' do
    let(:production) { FactoryBot.create(:production_with_reserved_seating) }
    let(:performance) do
      FactoryBot.create(:reserved_seating, production: production,
                                           performance_date: Date.current + 1.day,
                                           performance_time: Time.parse('19:00'))
    end

    before do
      SeatAssignment.available_seat_assignments(performance)
      user_double = double('User', id: 1, email: 'test@example.com', role: User::BOXOFFICE,
                                   ability: Ability.new(nil))
      allow(controller).to receive(:current_user).and_return(user_double)
      stub_authorization
      allow(controller).to receive(:current_ability).and_return(Object.new.extend(CanCan::Ability).tap { |a| a.can :manage, :all })
    end

    def allocated_class(holds_seats:)
      tc = FactoryBot.create(:ticket_class, production: production, holds_seats: holds_seats)
      tca = performance.ticket_class_allocations.find_or_initialize_by(ticket_class: tc)
      tca.available = true
      tca.save!
      tc
    end

    it 'routes the non-seat ticket to its split order without touching seats' do
      seat_class = allocated_class(holds_seats: true)
      addon_class = allocated_class(holds_seats: false)

      order = TicketOrder.new(
        status: Order::NEW,
        performance: performance,
        address: FactoryBot.create(:address),
        payment_type: FactoryBot.create(:cash_payment_type)
      )
      seats = 2.times.map do
        sa = performance.seat_assignments.reload.find { |a| a.status == SeatAssignment::AVAILABLE }
        sa.update!(order_uuid: order.uuid, ticket_class_id: seat_class.id, status: SeatAssignment::ASSIGNED)
        order.seats << sa
        order.ticket_line_items << FactoryBot.build(:ticket_line_item, ticket_class: seat_class,
                                                                       ticket_count: 1,
                                                                       seat_assignment_id: sa.id, order: order)
        sa
      end
      addon_tli = FactoryBot.build(:ticket_line_item, ticket_class: addon_class,
                                                      ticket_count: 1, order: order)
      order.ticket_line_items << addon_tli
      order.save!
      order.payments << FactoryBot.build(:cash_payment, number_of_tickets: 3, amount: order.total_due)
      order.status = Order::PROCESSED
      order.save!

      seat_tlis = order.ticket_line_items.select { |t| t.seat_assignment_id.present? }
      addon_tli = order.ticket_line_items.find { |t| t.ticket_class_id == addon_class.id }

      patch :finalize_split, params: {
        id: order.id,
        splits: ['Order 1', 'Order 2', 'Order 2'],
        tlis: [seat_tlis[0].id, seat_tlis[1].id, addon_tli.id],
        ticket_classes: [seat_class.id, seat_class.id, addon_class.id],
        seats: [seats[0].seat_id, seats[1].seat_id, 0],
        seat_assignments: [seats[0].id, seats[1].id, 0]
      }

      expect(flash[:error]).to be_blank
      expect(order.reload.status).to eq(Order::SPLIT)
      splits = TicketOrder.where(split_source_id: order.id).order(:id).to_a
      expect(splits.size).to eq(2)

      addon_orders = splits.select { |o| o.ticket_line_items.any? { |t| t.ticket_class_id == addon_class.id } }
      expect(addon_orders.size).to eq(1)
      addon_split_tli = addon_orders.first.ticket_line_items.find { |t| t.ticket_class_id == addon_class.id }
      expect(addon_split_tli.seat_assignment_id).to be_nil
      expect(splits.map { |o| o.seats.count }.sort).to eq([1, 1])
    end
  end

  # Box office entry at a venue that offers digital tickets: staff choose,
  # pickup is preselected until a performance is known, and a digital order
  # without a real email is placed as pickup.
  describe 'delivery choice on box office entry' do
    render_views

    let(:box_office_user) { FactoryBot.create(:user, is_box_office_user: true) }
    let(:location) { FactoryBot.create(:location) }
    let(:digital_venue) { FactoryBot.create(:venue, location: location) }
    let(:plain_venue) { FactoryBot.create(:venue, location: FactoryBot.create(:location)) }
    let(:cash) { FactoryBot.create(:cash_payment_type) }

    before do
      FactoryBot.create(:visit_block, :digital_ticket, location: location, venues: [digital_venue])
      allow(controller).to receive(:current_user).and_return(box_office_user)
      allow(Resque).to receive(:enqueue)
    end

    def production_at(venue)
      FactoryBot.create(:production, venue: venue, capacity: 20)
    end

    def performance_of(production)
      tc = FactoryBot.create(:ticket_class, production: production, class_code: "BOX#{SecureRandom.hex(2).upcase}")
      performance = FactoryBot.create(:performance, production: production, performance_date: Date.current + 7.days,
                                                    performance_time: Time.zone.parse('19:00'))
      [performance, tc]
    end

    def new_order_page(venue)
      cash
      post :new_for_production, params: { new_production_id: production_at(venue).id }
      expect(response).to have_http_status(:ok)
      Nokogiri::HTML(response.body)
    end

    # The line item carries both the class id and code, as the entry form
    # posts them (the code autocomplete fills the hidden id).
    def place(email:, digital: '1', class_attrs: {}, count: 2)
      performance, tc = performance_of(production_at(digital_venue))
      tc.update!(class_attrs) if class_attrs.any?
      post :create, params: {
        submit_action: 'Place Order', uuid: SecureRandom.uuid,
        ticket_order: { performance_code: performance.performance_code, payment_type_id: cash.id,
                        digital_ticket: digital,
                        address_attributes: { full_name: 'Walk Up', email: email },
                        ticket_line_items_attributes: { '0' => { ticket_class_id: tc.id, ticket_class_code: tc.class_code,
                                                                 ticket_count: count } } }
      }
      performance
    end

    def placed_order(performance)
      TicketOrder.find_by(performance_id: performance.id, status: Order::PROCESSED)
    end

    def fallback_sentence
      Admin::TicketOrdersController::PICKUP_FALLBACK_SENTENCE
    end

    it 'offers the choice with pickup preselected and box office wording at a digital venue' do
      page = new_order_page(digital_venue)

      expect(page.at_css('fieldset.delivery-choice legend').text).to eq('Tickets')
      expect(page.at_css('label[for="ticket_order_digital_ticket_true"]').text).to eq('Email a digital ticket')
      expect(page.at_css('#ticket_order_digital_ticket_false')['checked']).to eq('checked')
      expect(page.at_css('#ticket_order_digital_ticket_true')['checked']).to be_nil
    end

    it 'leaves the choice out at a venue without a digital block' do
      page = new_order_page(plain_venue)

      expect(page.at_css('fieldset.delivery-choice')).to be_nil
    end

    it 'places a digital order with a ticket token for a patron with an email' do
      performance = place(email: 'walkup@example.com')

      order = TicketOrder.find_by(performance_id: performance.id)
      expect(flash[:error]).to be_blank
      expect(order).to be_processed
      expect(order).to be_digital_ticket
      expect(order.ticket_token).to be_present
    end

    it 'places a digital order without an email as pickup and says so' do
      performance = place(email: '')

      order = placed_order(performance)
      expect(order).to be_present
      expect(order).not_to be_digital_ticket
      expect(flash[:error]).to be_blank
      expect(flash[:notice]).to include('Order was successfully processed')
      expect(flash[:notice]).to include(fallback_sentence)
      expect(Nokogiri::HTML(response.body).text).to include(fallback_sentence)
    end

    it 'adds no pickup sentence to a digital order with an email' do
      performance = place(email: 'walkup@example.com')

      expect(placed_order(performance)).to be_digital_ticket
      expect(flash[:notice].to_s).not_to include(fallback_sentence)
    end

    it 'adds no pickup sentence when pickup was chosen and there is no email' do
      performance = place(email: '', digital: '0')

      order = placed_order(performance)
      expect(order).to be_present
      expect(order).not_to be_digital_ticket
      expect(flash[:notice].to_s).not_to include(fallback_sentence)
    end

    it 'adds no pickup sentence when a pickup-only class keeps a digital order without email at pickup' do
      performance = place(email: '', class_attrs: { admission: 'physical_only' })

      order = placed_order(performance)
      expect(order).to be_present
      expect(order).not_to be_digital_ticket
      expect(flash[:notice].to_s).not_to include(fallback_sentence)
    end

    it 'keeps the posted delivery choice when a failed create re-renders the form' do
      # More tickets than the production's capacity of 20: not placed.
      performance = place(email: 'walkup@example.com', digital: '0', count: 25)

      expect(placed_order(performance)).to be_nil
      page = Nokogiri::HTML(response.body)
      expect(page.at_css('#ticket_order_digital_ticket_false')['checked']).to eq('checked')
      expect(page.at_css('#ticket_order_digital_ticket_true')['checked']).to be_nil
    end

    describe 'GET #autocomplete_performance_performance_code' do
      let(:show_date) { Date.current + 3.days }

      around do |example|
        travel_to(Time.zone.local(show_date.year, show_date.month, show_date.day, 12)) { example.run }
      end

      def performance_at(production, hour)
        FactoryBot.create(:performance, production: production, performance_date: show_date,
                                        performance_time: Time.zone.local(show_date.year, show_date.month,
                                                                          show_date.day, hour))
      end

      def suggestions(production)
        get :autocomplete_performance_performance_code, params: { production_id: production.id, term: '' }
        expect(response).to have_http_status(:ok)
        response.parsed_body.to_h { |item| [item['value'], item['digital_default']] }
      end

      it 'carries digital_default per performance by the two-hour rule' do
        production = production_at(digital_venue)
        evening = performance_at(production, 19)
        soon = performance_at(production, 13)

        expect(suggestions(production)).to eq(evening.performance_code => true, soon.performance_code => false)
      end

      it 'carries digital_default false at a venue without digital tickets' do
        production = production_at(plain_venue)
        evening = performance_at(production, 19)

        expect(suggestions(production)).to eq(evening.performance_code => false)
      end
    end
  end

  # The order page: the delivery line in the Tickets box, with the one-click
  # Issue Digital Ticket / Issue Paper Ticket switch while the choice may
  # still change. The notes form carries no delivery radios.
  describe 'delivery choice on the order page' do
    render_views

    let(:box_office_user) { FactoryBot.create(:user, is_box_office_user: true) }

    before do
      allow(controller).to receive(:current_user).and_return(box_office_user)
      allow(Resque).to receive(:enqueue)
    end

    def processed_order(at_digital_venue: true, digital: false, traits: [])
      order = FactoryBot.create(:ticket_order, :for_a_pair_of_tickets, :paid_with_cash, *traits)
      venue = order.performance.production.venue
      FactoryBot.create(:visit_block, :digital_ticket, location: venue.location, venues: [venue]) if at_digital_venue
      order.update!(digital_ticket: true) if digital
      order.reload
    end

    def show_page(order)
      get :show, params: { id: order.id }
      expect(response).to have_http_status(:ok)
      Nokogiri::HTML(response.body)
    end

    def notes_form(page)
      page.at_css('#update_note_control form')
    end

    def tickets_fieldset(page)
      page.css('fieldset').find { |fieldset| fieldset.at_css('> legend')&.text&.squish == 'Tickets' }
    end

    def delivery_line(page)
      page.at_css('.delivery-choice__line')
    end

    def issue_link(page, label)
      page.css('a.delivery-choice__issue').find { |link| link.text.squish == label }
    end

    describe 'the delivery line' do
      it 'shows a pickup order inside the Tickets fieldset with an Issue Digital Ticket link' do
        order = processed_order
        page = show_page(order)

        fieldset = tickets_fieldset(page)
        expect(fieldset).to be_present
        line = fieldset.at_css('.delivery-choice__line')
        expect(line.at_css('.delivery-choice__current').text.squish).to eq('Box office pickup')
        link = issue_link(page, 'Issue Digital Ticket')
        expect(link['href']).to eq(issue_digital_ticket_admin_ticket_order_path(order))
        expect(link['data-method']).to eq('patch')
        expect(link['class'].split).to include('button')
        expect(link.parent['class'].split).to include('text-right')
        expect(issue_link(page, 'Issue Paper Ticket')).to be_nil
      end

      it 'is no longer shown under the Buyer box' do
        page = show_page(processed_order)

        expect(page.css('.delivery-choice__line').size).to eq(1)
        expect(page.css('.delivery-choice__current').size).to eq(1)
        expect(tickets_fieldset(page).at_css('.delivery-choice__current')).to be_present
      end

      it 'shows a digital order as digital with an Issue Paper Ticket link' do
        order = processed_order(digital: true)
        page = show_page(order)

        expect(delivery_line(page).at_css('.delivery-choice__current').text.squish).to eq('Digital ticket')
        link = issue_link(page, 'Issue Paper Ticket')
        expect(link['href']).to eq(issue_paper_ticket_admin_ticket_order_path(order))
        expect(link['data-method']).to eq('patch')
        expect(link['class'].split).to include('button')
        expect(link.parent['class'].split).to include('text-right')
        expect(issue_link(page, 'Issue Digital Ticket')).to be_nil
      end

      it 'offers no Issue Digital Ticket link when the order has no email address' do
        order = processed_order
        order.address.update_columns(email: nil)
        page = show_page(order)

        expect(delivery_line(page).text.squish).to eq('Box office pickup')
        expect(page.css('a.delivery-choice__issue')).to be_empty
      end

      it 'offers no Issue Digital Ticket link when a ticket class is Physical Only' do
        order = processed_order
        order.ticket_line_items.first.ticket_class.update!(admission: 'physical_only')
        page = show_page(order)

        expect(delivery_line(page).text.squish).to eq('Box office pickup')
        expect(page.css('a.delivery-choice__issue')).to be_empty
      end

      it 'shows the line without a link on a Fulfilled digital order' do
        order = processed_order(digital: true)
        order.update_column(:status, Order::FULFILLED)
        page = show_page(order)

        expect(delivery_line(page).text.squish).to eq('Digital ticket')
        expect(page.css('a.delivery-choice__issue')).to be_empty
      end

      it 'has no delivery line at a venue without digital tickets' do
        page = show_page(processed_order(at_digital_venue: false))

        expect(delivery_line(page)).to be_nil
        expect(page.css('a.delivery-choice__issue')).to be_empty
      end

      it 'puts the line and the Update seating button inside the Tickets fieldset for reserved seating' do
        order = processed_order(traits: [:reserved_seating])
        page = show_page(order)

        fieldset = tickets_fieldset(page)
        expect(fieldset.at_css('.delivery-choice__line')).to be_present
        button = fieldset.at_css('a#seating-control')
        expect(button).to be_present
        expect(button.parent['class'].split).to include('small-4', 'text-right')
        expect(button.parent.parent.at_css('#seatinglist')).to be_present
      end
    end

    describe 'the order page header' do
      it 'right-aligns the status label in its cell' do
        page = show_page(processed_order)

        label = page.at_css('#order-status')
        expect(label).to be_present
        expect(label.ancestors('.text-right')).not_to be_empty
      end
    end

    describe 'the Buyer box tags' do
      let(:admin_user) { FactoryBot.create(:admin_user) }

      before { allow(controller).to receive(:current_user).and_return(admin_user) }

      def tag_page(*labels)
        order = processed_order
        labels.each { |label| order.address.address_tags.create!(tag_label: label, tag_value: 'x') }
        show_page(order)
      end

      it 'hides the LGL ID and External ID tags and keeps an ordinary tag' do
        page = tag_page(AddressTag::LGL_ID, AddressTag::EXTERNAL_ID, 'Season Subscriber')
        text = page.at_css('#address_tags').text

        expect(text).to include('Season Subscriber')
        expect(text).not_to include(AddressTag::LGL_ID)
        expect(text).not_to include(AddressTag::EXTERNAL_ID)
      end

      it 'still shows the LGL Review tag' do
        page = tag_page(AddressTag::LGL_REVIEW, AddressTag::LGL_ID)
        text = page.at_css('#address_tags').text

        expect(text).to include(AddressTag::LGL_REVIEW)
        expect(text).not_to include(AddressTag::LGL_ID)
      end
    end

    describe 'the notes form' do
      it 'keeps the Save update button and shows no radios at a venue without digital tickets' do
        form = notes_form(show_page(processed_order(at_digital_venue: false)))

        expect(form.at_css('input[type="submit"][value="Save update"]')).to be_present
        expect(form.css('input[name="ticket_order[digital_ticket]"]')).to be_empty
      end

      it 'shows no delivery radios on an editable digital order' do
        form = notes_form(show_page(processed_order(digital: true)))

        expect(form.css('input[name="ticket_order[digital_ticket]"]')).to be_empty
        expect(form.at_css('fieldset.delivery-choice')).to be_nil
        expect(form.at_css('input[type="submit"][value="Save update"]')).to be_present
      end

      it 'shows no radios on a Fulfilled order' do
        order = processed_order(digital: true)
        order.update_column(:status, Order::FULFILLED)
        form = notes_form(show_page(order))

        expect(form.css('input[name="ticket_order[digital_ticket]"]')).to be_empty
        expect(form.at_css('input[type="submit"][value="Save update"]')).to be_present
      end
    end

    describe 'POST #update_notes' do
      def update_notes(order, digital: nil)
        ticket_order = { hold_under: 'Walk Up' }
        ticket_order[:digital_ticket] = digital unless digital.nil?
        post :update_notes, params: { id: order.id, notes: 'Called ahead', ticket_order: ticket_order }
        expect(response).to redirect_to(action: 'show', id: order.id)
      end

      it 'ignores a posted digital choice on a pickup order' do
        order = processed_order

        update_notes(order, digital: 'true')

        order.reload
        expect(order).not_to be_digital_ticket
        expect(order.ticket_token).to be_nil
        expect(order.notes).to eq('Called ahead')
        expect(flash[:notice]).to eq('Note updated.')
      end

      it 'ignores a posted pickup choice on a digital order' do
        order = processed_order(digital: true)

        update_notes(order, digital: 'false')

        expect(order.reload).to be_digital_ticket
        expect(flash[:notice]).to eq('Note updated.')
      end

      it 'leaves the choice alone on a plain notes update' do
        order = processed_order(digital: true)

        update_notes(order)

        order.reload
        expect(order).to be_digital_ticket
        expect(order.notes).to eq('Called ahead')
        expect(flash[:notice]).to eq('Note updated.')
      end
    end

    describe 'PATCH #issue_digital_ticket' do
      let(:refusal) { 'This order cannot be issued as a digital ticket.' }

      def issue_digital_ticket(order)
        patch :issue_digital_ticket, params: { id: order.id }
      end

      it 'makes a pickup order digital, issues a token and resends the confirmation' do
        order = processed_order
        expect(order.ticket_token).to be_nil
        expect_any_instance_of(TicketOrder).to receive(:resend_confirmation!).once

        issue_digital_ticket(order)

        order.reload
        expect(order).to be_digital_ticket
        expect(order.ticket_token).to be_present
        expect(flash[:notice]).to eq('Digital ticket issued. Resent confirmation email.')
        expect(flash[:error]).to be_blank
        expect(response).to redirect_to(admin_ticket_order_path(order))
      end

      it 'refuses an order without an email address' do
        order = processed_order
        order.address.update_columns(email: nil)

        expect_refusal(order)
      end

      it 'refuses an order with a ticket class that is Physical Only' do
        order = processed_order
        order.ticket_line_items.first.ticket_class.update!(admission: 'physical_only')

        expect_refusal(order)
      end

      it 'refuses an order at a venue without digital tickets' do
        expect_refusal(processed_order(at_digital_venue: false))
      end

      it 'refuses a Fulfilled order' do
        order = processed_order
        order.update_column(:status, Order::FULFILLED)

        expect_refusal(order)
      end

      def expect_refusal(order)
        expect_any_instance_of(TicketOrder).not_to receive(:resend_confirmation!)

        issue_digital_ticket(order)

        order.reload
        expect(order).not_to be_digital_ticket
        expect(order.ticket_token).to be_nil
        expect(flash[:error]).to eq(refusal)
        expect(flash[:notice]).to be_blank
        expect(response).to redirect_to(admin_ticket_order_path(order))
      end
    end

    describe 'PATCH #issue_paper_ticket' do
      let(:refusal) { 'This order cannot be switched to box office pickup.' }

      def issue_paper_ticket(order)
        patch :issue_paper_ticket, params: { id: order.id }
      end

      it 'makes a digital order pickup, keeps its token and sends nothing' do
        order = processed_order(digital: true)
        token = order.ticket_token
        expect_any_instance_of(TicketOrder).not_to receive(:resend_confirmation!)

        issue_paper_ticket(order)

        order.reload
        expect(order).not_to be_digital_ticket
        expect(order.ticket_token).to eq(token)
        expect(flash[:notice]).to eq('This order is now a box office pickup. The digital ticket code will no longer admit.')
        expect(response).to redirect_to(admin_ticket_order_path(order))
      end

      it 'refuses a pickup order' do
        order = processed_order

        issue_paper_ticket(order)

        expect(order.reload).not_to be_digital_ticket
        expect(flash[:error]).to eq(refusal)
        expect(flash[:notice]).to be_blank
        expect(response).to redirect_to(admin_ticket_order_path(order))
      end

      it 'refuses a Fulfilled digital order' do
        order = processed_order(digital: true)
        order.update_column(:status, Order::FULFILLED)

        issue_paper_ticket(order)

        expect(order.reload).to be_digital_ticket
        expect(flash[:error]).to eq(refusal)
        expect(flash[:notice]).to be_blank
      end
    end

    describe 'who may issue' do
      it 'lets an administrator issue a digital ticket' do
        allow(controller).to receive(:current_user).and_return(FactoryBot.create(:admin_user))
        allow_any_instance_of(TicketOrder).to receive(:resend_confirmation!)
        order = processed_order

        patch :issue_digital_ticket, params: { id: order.id }

        expect(order.reload).to be_digital_ticket
      end

      it 'lets an administrator issue a paper ticket' do
        allow(controller).to receive(:current_user).and_return(FactoryBot.create(:admin_user))
        order = processed_order(digital: true)

        patch :issue_paper_ticket, params: { id: order.id }

        expect(order.reload).not_to be_digital_ticket
      end

      context 'as a theater user' do
        before { allow(controller).to receive(:current_user).and_return(FactoryBot.create(:user)) }

        it 'does not issue a digital ticket' do
          order = processed_order
          expect_any_instance_of(TicketOrder).not_to receive(:resend_confirmation!)

          patch :issue_digital_ticket, params: { id: order.id }

          expect(order.reload).not_to be_digital_ticket
          expect(flash[:alert]).to eq('You are not authorized to access this page.')
          expect(response).to redirect_to(root_path)
        end

        it 'does not issue a paper ticket' do
          order = processed_order(digital: true)

          patch :issue_paper_ticket, params: { id: order.id }

          expect(order.reload).to be_digital_ticket
          expect(flash[:alert]).to eq('You are not authorized to access this page.')
          expect(response).to redirect_to(root_path)
        end
      end
    end
  end

  # Add to Order never offers a delivery choice or presets one: an addition
  # keeps its target order's delivery.
  describe 'GET #add_to delivery choice' do
    render_views

    include_context 'digital ticket orders'

    around { |example| travel_to(door_noon) { example.run } }

    let(:box_office_user) { FactoryBot.create(:user, is_box_office_user: true) }

    before do
      allow(controller).to receive(:current_user).and_return(box_office_user)
      allow(Resque).to receive(:enqueue)
    end

    it 'renders no delivery choice at a digital venue' do
      target = door_order(digital: false, date: door_date + 1.day)
      get :add_to, params: { id: target.id }

      expect(response).to have_http_status(:ok)
      expect(target.performance.production.venue.offers_digital_tickets?).to be true
      expect(Nokogiri::HTML(response.body).at_css('fieldset.delivery-choice')).to be_nil
    end
  end

  # The order page: how the order was fulfilled and the door scans of its ticket.
  describe 'fulfillment and door scans on the order page' do
    render_views

    include_context 'digital ticket orders'

    around { |example| travel_to(door_noon) { example.run } }

    let(:box_office_user) { FactoryBot.create(:user, is_box_office_user: true) }
    let(:device) { FactoryBot.create(:scanner_device, name: 'North door') }

    before do
      allow(controller).to receive(:current_user).and_return(box_office_user)
      allow(Resque).to receive(:enqueue)
    end

    def show_page(order)
      get :show, params: { id: order.id }
      expect(response).to have_http_status(:ok)
      Nokogiri::HTML(response.body)
    end

    # The column holding the Buyer fieldset, and its fieldset legends in page order.
    def buyer_column(page)
      page.css('legend').find { |node| node.text.squish == 'Buyer' }.ancestors('.cell').first
    end

    def legends_in(node)
      node.css('legend').map { |legend| legend.text.squish }
    end

    # A Fulfilled order printed at the box office, the way the fulfil action stamps it.
    def paper_fulfilled_order
      order = door_order(digital: false)
      order.update_columns(status: Order::FULFILLED, fulfilled_via: 'paper', fulfilled_at: Time.current)
      order.reload
    end

    it 'shows Door scans under the Buyer and no Fulfilled line for a digitally admitted order' do
      order = door_order
      DigitalTicket::Scan.call(device: device, code: order.ticket_token)
      order.reload
      expect(order.fulfillment_method).to eq(:digital)

      page = show_page(order)

      expect(page.at_css('p.fulfillment__current')).to be_nil
      column = buyer_column(page)
      expect(legends_in(column)).to eq(['Buyer', 'Door scans'])
      rows = column.css('table.order-door-scans tbody tr')
      expect(rows.size).to eq(1)
      expect(rows.first.text).to include('North door')
      expect(rows.first.text).to include('Admitted')
      expect(page.css('table.order-door-scans').size).to eq(1)
    end

    it 'shows the Fulfilled line and no Door scans for a paper-fulfilled order' do
      order = paper_fulfilled_order

      page = show_page(order)

      expect(page.at_css('p.fulfillment__current').text.squish).to eq(
        "Fulfilled: Paper ticket, #{order.fulfilled_at.to_formatted_s(:short_date_and_time)}"
      )
      expect(page.at_css('table.order-door-scans')).to be_nil
    end

    it 'shows the Fulfilled line, then Door scans, for a paper-fulfilled order with a refused scan' do
      order = paper_fulfilled_order
      FactoryBot.create(:ticket_scan, scanner_device: device, order: order, scanned_at: 1.minute.ago,
                                      result: TicketScan::NOT_VALID)

      page = show_page(order)

      column = buyer_column(page)
      line = column.at_css('p.fulfillment__current')
      expect(line.text.squish).to start_with('Fulfilled: Paper ticket, ')
      scans = column.at_css('table.order-door-scans')
      expect(scans).to be_present
      nodes = column.css('p.fulfillment__current, table.order-door-scans')
      expect(nodes.map(&:name)).to eq(%w[p table])
    end

    it 'keeps the Was fulfilled line for an Unclaimed order that was admitted digitally' do
      order = door_order
      DigitalTicket::Scan.call(device: device, code: order.ticket_token)
      order.reload.update_columns(status: Order::UNCLAIMED, fulfilled_at: nil)

      page = show_page(order.reload)

      expect(page.at_css('p.fulfillment__current').text.squish).to eq('Was fulfilled: Digital ticket')
      expect(buyer_column(page).at_css('table.order-door-scans')).to be_present
    end

    def fulfill_link(page)
      page.css('a').find { |node| node.text.squish == 'Fulfill Order' }
    end

    it 'shows no Fulfill Order button on a Processed digital order' do
      expect(fulfill_link(show_page(door_order))).to be_nil
    end

    it 'shows Fulfill Order as a plain link with no confirm data on a pickup order' do
      order = door_order(digital: false)

      link = fulfill_link(show_page(order))

      expect(link).to be_present
      expect(link['href']).to end_with("/orders/#{order.id}/fulfill")
      expect(link.attributes.keys.grep(/\Adata-/)).to be_empty
    end

    it 'has no Fulfilled line and no Door scans for an order with no scans' do
      page = show_page(door_order)

      expect(page.at_css('p.fulfillment__current')).to be_nil
      expect(response.body).not_to include('Door scans')
      expect(page.at_css('table.order-door-scans')).to be_nil
    end
  end

  describe 'GET #reprint' do
    include_context 'digital ticket orders'

    around { |example| travel_to(door_noon) { example.run } }

    let(:box_office_user) { FactoryBot.create(:user, is_box_office_user: true) }

    before { allow(controller).to receive(:current_user).and_return(box_office_user) }

    def fulfilled_order
      order = door_order(digital: false)
      order.update_columns(status: Order::FULFILLED, fulfilled_via: 'paper', fulfilled_at: Time.current)
      order.reload
    end

    it 'queues nothing and says why when the venue is set to the CSV list' do
      door_venue.update!(ticket_printer: 'csv_list')
      order = fulfilled_order
      allow(PrintingService).to receive(:reprint_order)

      get :reprint, params: { id: order.id }

      expect(PrintingService).not_to have_received(:reprint_order)
      expect(flash[:error]).to eq("Nothing to reprint: this order's venue is set to CSV list (no printing).")
      expect(flash[:notice]).to be_nil
    end

    it 'reprints a fulfilled order on its venue printer otherwise' do
      order = fulfilled_order
      allow(PrintingService).to receive(:reprint_order).with(order.id).and_return('batch-42')

      get :reprint, params: { id: order.id }

      expect(PrintingService).to have_received(:reprint_order).with(order.id)
      expect(flash[:notice]).to start_with('Ticket reprinted on ').and end_with('(batch: batch-42)')
      expect(flash[:error]).to be_nil
    end
  end
end
