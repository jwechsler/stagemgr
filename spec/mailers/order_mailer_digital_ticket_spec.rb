require 'rails_helper'

# A digital order's confirmation and reminder carry its QR code as an inline
# JPEG under the location's digital-ticket block, and say the ticket is below
# instead of sending the patron to the box office. A pickup order at the same
# venue keeps the pickup sentence and gets neither.
RSpec.describe OrderMailer, type: :mailer do
  let!(:house) { FactoryBot.create(:theater, name: 'House Theater') }
  let!(:home_location) do
    FactoryBot.create(:location, home: true, name: 'Main Building', street_address: '100 Main St',
                                 city_state_zip: 'Springfield, IL 62701', doors_open_minutes_before: 30)
  end
  let!(:getting_here_block) do
    FactoryBot.create(:visit_block, location: home_location, title: 'Getting Here', body: 'Take the **Red Line**.')
  end
  let(:venue) { FactoryBot.create(:venue, location: home_location) }
  let!(:digital_block) do
    FactoryBot.create(:visit_block, :digital_ticket, location: home_location, venues: [venue],
                                                     title: 'Your Ticket at the Door',
                                                     body: 'Show **this code** to the usher.')
  end
  let(:theater) { FactoryBot.create(:theater) }
  let(:address) { FactoryBot.create(:address, email: 'customer@example.com') }
  let(:payment_type) { FactoryBot.create(:cash_payment_type) }

  let(:pickup_sentence) { 'will be waiting at the' }
  let(:below_phrase) { 'Your digital ticket is below in this email' }

  def production_at(name:, production_class: Production::PRIMETIME, factory: :production)
    FactoryBot.create(factory, theater: theater, venue: venue, name: name, production_class: production_class)
  end

  def performance_of(production)
    FactoryBot.create(:performance, production: production, performance_date: Date.current + 7.days)
  end

  # A Processed order for a pair of tickets, digital unless told otherwise.
  def order_for(production, digital: true, traits: %i[for_a_pair_of_tickets paid_with_cash])
    order = FactoryBot.create(:ticket_order, *traits, performance: performance_of(production), address: address)
    finish(order, digital: digital)
  end

  def finish(order, digital:)
    order.hold_under = 'Test Customer'
    order.status = Order::PROCESSED
    order.digital_ticket = digital
    order.save!
    expect(order.reload.digital_ticket).to be(digital)
    order
  end

  def html(mail)
    (mail.html_part || mail).body.decoded
  end

  def text(mail)
    Nokogiri::HTML(html(mail)).text.squish
  end

  def visit_section(mail)
    text(mail)[/About your visit to.*?(?=And The Obligatory Legal Speak)/].to_s
  end

  def inline_attachments(mail)
    mail.attachments.select(&:inline?)
  end

  def confirmation(order)
    OrderMailer.ticket_confirmation(order)
  end

  def reminder(order)
    OrderMailer.performance_reminder(order, nil, nil, true)
  end

  let(:regular_production) { production_at(name: 'Regular Play') }
  let(:reserved_production) do
    production_at(name: 'Reserved Play', factory: :production_with_reserved_seating)
  end
  # Conference is not a performing class: its mail is the generic confirmation
  # and reminder (Production#use_ticket_email_templates?).
  let(:generic_production) { production_at(name: 'Conference Event', production_class: Production::CONFERENCE) }

  shared_examples 'a mail carrying the digital ticket' do
    it 'has exactly one inline JPEG attachment, the QR code' do
      attachments = inline_attachments(mail)

      expect(attachments.size).to eq(1)
      expect(mail.attachments.size).to eq(1)
      qr = attachments.first
      expect(qr.filename).to eq(DigitalTicket::QR_ATTACHMENT)
      expect(qr.mime_type).to eq('image/jpeg')
      expect(qr.body.decoded.byteslice(0, 2).bytes).to eq([0xFF, 0xD8])
    end

    it 'shows the QR code by its content id' do
      expect(html(mail)).to include(%(src="#{inline_attachments(mail).first.url}"))
      expect(inline_attachments(mail).first.url).to start_with('cid:')
    end

    it 'prints the digital block title and its rendered markdown body' do
      expect(text(mail)).to include('Your Ticket at the Door', 'Show this code to the usher.')
      expect(html(mail)).to include('<strong>this code</strong>')
    end

    it 'does not link to the public ticket page' do
      url = DigitalTicket.url_for(order)

      expect(text(mail)).not_to include('Trouble seeing the code')
      expect(text(mail)).not_to include(url)
      expect(html(mail)).not_to include(url)
      expect(html(mail)).not_to include(order.ticket_token)
    end

    it 'leaves out the pickup sentence' do
      expect(text(mail)).not_to include(pickup_sentence)
    end
  end

  shared_examples 'a mail for a pickup order' do
    it 'has no attachment and no digital block' do
      expect(mail.attachments).to be_empty
      expect(text(mail)).not_to include('Your Ticket at the Door', 'Show this code to the usher.', 'Your digital ticket')
      expect(html(mail)).not_to include('/t/')
    end
  end

  describe '#ticket_confirmation' do
    context 'with a digital general admission order' do
      let(:order) { order_for(regular_production) }
      let(:mail) { confirmation(order) }

      it_behaves_like 'a mail carrying the digital ticket'

      it 'gives the order line with the ticket count and no seats' do
        expect(text(mail)).to include("Order ##{order.id} · 2 tickets")
        expect(text(mail)).not_to match(/Order ##{order.id} · 2 tickets · Seats?/)
      end

      it 'says the digital ticket is below' do
        expect(text(mail)).to include(below_phrase)
      end

      it 'keeps the digital block out of the About your visit list' do
        section = visit_section(mail)

        expect(section).to include('Getting Here')
        expect(section).not_to include('Your Ticket at the Door')
        expect(section).not_to include('Show this code to the usher.')
      end
    end

    context 'with a digital reserved-seating order' do
      let(:order) { order_for(reserved_production, traits: %i[reserved_seating for_a_pair_of_tickets paid_with_cash]) }
      let(:mail) { confirmation(order) }

      it_behaves_like 'a mail carrying the digital ticket'

      it 'gives the order line with the ticket count and no seat labels' do
        labels = order.seats.map { |sa| sa.seat.location }.sort
        order_line = text(mail)[/Order ##{order.id} · 2 tickets.{0,12}/]

        expect(labels.size).to eq(2)
        expect(order_line).to be_present
        expect(order_line).not_to match(/·\s*Seats?/)
        labels.each { |label| expect(order_line).not_to include(label) }
      end

      it 'names each seat once, in the seating sentence' do
        labels = order.seats.map { |sa| sa.seat.location }.sort

        labels.each { |label| expect(text(mail).scan(label).size).to eq(1), "#{label} in: #{text(mail)}" }
      end
    end

    context 'with a pickup order at the same venue' do
      let(:order) { order_for(regular_production, digital: false) }
      let(:mail) { confirmation(order) }

      it_behaves_like 'a mail for a pickup order'

      it 'keeps the pickup sentence' do
        expect(text(mail)).to include('will be waiting at the box office under Test Customer')
        expect(text(mail)).not_to include(below_phrase)
      end
    end

    context 'with a digital order for a generic (non-performing) production' do
      let(:order) { order_for(generic_production) }
      let(:mail) { confirmation(order) }

      it_behaves_like 'a mail carrying the digital ticket'

      it 'gives the order line' do
        expect(text(mail)).to include("Order ##{order.id} · 2 tickets")
      end
    end

    context 'with a pickup order for a generic production' do
      let(:order) { order_for(generic_production, digital: false) }
      let(:mail) { confirmation(order) }

      it_behaves_like 'a mail for a pickup order'
    end

    context 'when the venue has since lost its digital block' do
      let(:order) { order_for(regular_production).tap { digital_block.destroy! } }
      let(:mail) { confirmation(order) }

      it 'still sends the QR code under the default heading' do
        expect(order.reload.digital_ticket).to be true
        expect(inline_attachments(mail).map(&:filename)).to eq([DigitalTicket::QR_ATTACHMENT])
        expect(html(mail)).to match(%r{<h4>\s*Your digital ticket\s*</h4>})
        expect(text(mail)).not_to include('Show this code to the usher.')
        expect(text(mail)).to include("Order ##{order.id} · 2 tickets")
      end
    end

    describe 'the digital confirmation sentence' do
      def sentence(order)
        text(confirmation(order))[/Your (tickets were purchased|digital ticket is below).*?\./].to_s
      end

      def expect_tidy(line)
        expect(line).not_to include(' ,')
        expect(line).not_to include(' .')
        expect(line).not_to include('  ')
      end

      it 'names the membership offer' do
        order = order_for(regular_production, traits: %i[for_a_pair_of_tickets paid_with_membership])
        offer = order.membership_payments.first.membership.membership_offer.name

        line = sentence(order)

        expect(line).to eq("Your tickets were purchased with your #{offer}, and your digital ticket is below in this email.")
        expect_tidy(line)
      end

      it 'names the flex pass' do
        order = order_for(regular_production, traits: %i[for_a_pair_of_tickets paid_with_flex_pass])

        line = sentence(order)

        expect(line).to eq('Your tickets were purchased with your flex pass, and your digital ticket is below in this email.')
        expect_tidy(line)
      end

      it 'says only that the ticket is below when nothing was charged' do
        production = regular_production
        performance = performance_of(production)
        free = FactoryBot.create(:ticket_class, production: production, class_code: 'DTFREE', ticket_price: 0)
        FactoryBot.create(:ticket_class_allocation, performance: performance, ticket_class: free, ticket_limit: 10)
        order = FactoryBot.create(:ticket_order, performance: performance, address: address)
        order.ticket_line_items.create!(ticket_class: free, ticket_count: 2)
        finish(order.reload, digital: true)
        expect(order.customer_visible_total).to be <= 0

        line = sentence(order)

        expect(line).to eq('Your digital ticket is below in this email.')
        expect(text(confirmation(order))).not_to include('total charge')
      end

      it 'gives the total charge' do
        order = order_for(regular_production)
        total = format('%0.2f', order.customer_visible_total)
        expect(order.customer_visible_total).to be_positive

        line = text(confirmation(order))[/Your digital ticket is below.*?\$[\d.]+\d\./].to_s

        expect(line).to eq("Your digital ticket is below in this email, and the total charge was $#{total}.")
        expect_tidy(line)
      end
    end
  end

  describe '#performance_reminder' do
    context 'with a digital general admission order' do
      let(:order) { order_for(regular_production) }
      let(:mail) { reminder(order) }

      it_behaves_like 'a mail carrying the digital ticket'

      it 'says the digital ticket is below' do
        expect(text(mail)).to include("We look forward to seeing you! #{below_phrase}.")
      end

      it 'gives the order line with the ticket count' do
        expect(text(mail)).to include("Order ##{order.id} · 2 tickets")
      end
    end

    context 'with a digital reserved-seating order' do
      let(:order) { order_for(reserved_production, traits: %i[reserved_seating for_a_pair_of_tickets paid_with_cash]) }
      let(:mail) { reminder(order) }

      it_behaves_like 'a mail carrying the digital ticket'

      it 'gives the order line with the ticket count and no seat labels' do
        labels = order.seats.map { |sa| sa.seat.location }.sort
        order_line = text(mail)[/Order ##{order.id} · 2 tickets.{0,12}/]

        expect(labels.size).to eq(2)
        expect(order_line).to be_present
        expect(order_line).not_to match(/·\s*Seats?/)
        labels.each { |label| expect(order_line).not_to include(label) }
      end

      it 'names each seat once, in the seating sentence' do
        labels = order.seats.map { |sa| sa.seat.location }.sort

        labels.each { |label| expect(text(mail).scan(label).size).to eq(1), "#{label} in: #{text(mail)}" }
      end
    end

    context 'with a pickup order at the same venue' do
      let(:order) { order_for(regular_production, digital: false) }
      let(:mail) { reminder(order) }

      it_behaves_like 'a mail for a pickup order'

      it 'keeps the pickup sentence' do
        expect(text(mail)).to include('will be waiting at the box office under Test Customer')
      end
    end

    context 'with a digital order for a generic production' do
      let(:order) { order_for(generic_production) }
      let(:mail) { reminder(order) }

      it_behaves_like 'a mail carrying the digital ticket'
    end

    context 'with a pickup order for a generic production' do
      let(:order) { order_for(generic_production, digital: false) }
      let(:mail) { reminder(order) }

      it_behaves_like 'a mail for a pickup order'
    end
  end

  # The inverse block: a pickup (non-digital) in-person order gets the
  # location's non-digital ticket block under its ticket summary; a digital
  # order at the same venue gets the digital block instead.
  describe 'the non-digital ticket block' do
    let!(:pickup_block) do
      FactoryBot.create(:visit_block, :non_digital_ticket, location: home_location, venues: [venue],
                                                           title: 'Picking Up Your Tickets',
                                                           body: 'Ask at the **front window**.')
    end
    let(:pickup_title) { 'Picking Up Your Tickets' }
    let(:pickup_body) { 'Ask at the front window.' }
    let(:bare_venue) { FactoryBot.create(:venue, location: home_location) }
    let(:stream_note) { 'Stream link: https://stream.example.com/watch' }

    def bare_production(production_class)
      FactoryBot.create(:production, theater: theater, venue: bare_venue, name: 'Bare Venue Play',
                                     production_class: production_class)
    end

    # The order with its in-person tickets swapped for virtual ones.
    def virtual_only(order)
      production = order.performance.production
      stream_class = FactoryBot.create(:ticket_class, production: production, class_code: 'STRM',
                                                      holds_seats: false, admission: 'virtual',
                                                      purchase_email_annotation: stream_note)
      FactoryBot.create(:ticket_class_allocation, performance: order.performance, ticket_class: stream_class,
                                                  ticket_limit: 10)
      order.ticket_line_items.each(&:destroy)
      FactoryBot.create(:ticket_line_item, ticket_class: stream_class, ticket_count: 2, order: order)
      order.reload
    end

    {
      'templated confirmation' => [Production::PRIMETIME, :confirmation],
      'templated reminder' => [Production::PRIMETIME, :reminder],
      'generic confirmation' => [Production::CONFERENCE, :confirmation],
      'generic reminder' => [Production::CONFERENCE, :reminder]
    }.each do |variant, (production_class, mailer)|
      describe "in the #{variant}" do
        let(:production) { production_at(name: 'Pickup Play', production_class: production_class) }

        define_method(:mail_for) { |order| send(mailer, order) }

        it 'gives a pickup order the block title and markdown body, once, outside About your visit' do
          mail = mail_for(order_for(production, digital: false))

          expect(text(mail)).to include(pickup_title, pickup_body)
          expect(html(mail)).to include('<strong>front window</strong>')
          expect(text(mail).scan(pickup_title).size).to eq(1)
          expect(visit_section(mail)).not_to include(pickup_title)
          expect(mail.attachments).to be_empty
        end

        it 'gives a digital order the digital block and not the non-digital text' do
          mail = mail_for(order_for(production))

          expect(text(mail)).to include('Your Ticket at the Door', 'Show this code to the usher.')
          expect(text(mail)).not_to include(pickup_title)
          expect(text(mail)).not_to include(pickup_body)
        end

        it 'gives a Physical Only order the non-digital block and the visit section, never the QR' do
          order = order_for(production, digital: false)
          # The same order's mail while its classes are still in_person.
          in_person_visit = visit_section(mail_for(order))
          order.ticket_line_items.map(&:ticket_class).uniq.each { |tc| tc.update_column(:admission, 'physical_only') }
          order.reload
          order.update(digital_ticket: true)
          expect(order.reload.digital_ticket).to be false
          expect(order).to be_attends_in_person

          mail = mail_for(order)

          expect(text(mail)).to include(pickup_title, pickup_body)
          # Only the templated (performing) mails carry a visit section; the
          # generic mails have none for an in-person order either.
          expect(visit_section(mail)).to eq(in_person_visit)
          if production_class == Production::PRIMETIME
            expect(visit_section(mail)).to include('Getting Here', 'Take the Red Line.')
          end
          expect(mail.attachments).to be_empty
          expect(text(mail)).not_to include('Your Ticket at the Door', 'Show this code to the usher.',
                                            'Your digital ticket')
        end

        it 'gives a pickup order at a venue without a non-digital block neither heading' do
          mail = mail_for(order_for(bare_production(production_class), digital: false))

          expect(text(mail)).not_to include(pickup_title, pickup_body)
          expect(text(mail)).not_to include('Your Ticket at the Door', 'Your digital ticket')
        end

        it 'leaves the block out of a virtual-only order' do
          order = virtual_only(order_for(production, digital: false))
          expect(order).not_to be_attends_in_person

          mail = mail_for(order)

          expect(text(mail)).not_to include(pickup_title)
          expect(text(mail)).not_to include(pickup_body)
        end
      end
    end
  end
end
