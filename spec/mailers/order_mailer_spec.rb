require 'rails_helper'

RSpec.describe OrderMailer, type: :mailer do
  describe 'emails for different production types and locations' do
    # Theater.default_theater drives every proper noun in the mail, and the
    # :theater factory names its theaters from a sequence -- so the house is
    # created first, by name, or the copy under test is whatever ran before it.
    let!(:house) { FactoryBot.create(:theater, name: 'House Theater') }
    # The house's own building. The :venue factory puts every venue here unless
    # a spec says otherwise, so it is created first with an address and the
    # visit blocks a patron of the house receives.
    let!(:home_location) do
      FactoryBot.create(:location, home: true, name: 'Main Building', street_address: '100 Main St',
                                   city_state_zip: 'Springfield, IL 62701', doors_open_minutes_before: 30)
    end
    let!(:getting_here_block) do
      FactoryBot.create(:visit_block, location: home_location, title: 'Getting Here',
                                      body: 'Take the **Red Line** to [Main St](https://transit.example.com/main).')
    end
    let!(:seating_policy_block) { FactoryBot.create(:visit_block, :seating_policy, location: home_location) }
    let(:theater) { FactoryBot.create(:theater) }
    let(:venue) { FactoryBot.create(:venue) }
    let(:address) { FactoryBot.create(:address, email: 'customer@example.com') }
    let(:payment_type) { FactoryBot.create(:cash_payment_type) }

    def production_at(venue, name:, production_class: Production::PRIMETIME)
      FactoryBot.create(:production, theater: theater, venue: venue, name: name,
                                     production_class: production_class)
    end

    def processed_order_for(production)
      performance = FactoryBot.create(:performance, production: production)
      order = FactoryBot.create(:ticket_order, :for_a_pair_of_tickets,
                                performance: performance, address: address, payment_type: payment_type)
      order.hold_under = 'Test Customer'
      order.status = Order::PROCESSED
      order.save!
      order
    end

    def body_text(mail)
      Nokogiri::HTML(mail.body.decoded).text.squish
    end

    # The visit section alone: from its heading to the legal footer. The
    # sidebar (contact information, which still prints the house or away
    # location's address) renders outside that span, so an assertion about
    # the section cannot be satisfied or broken by it.
    def visit_section(mail)
      body_text(mail)[/About your visit to.*?(?=And The Obligatory Legal Speak)/].to_s
    end

    let(:regular_production) { production_at(venue, name: 'Regular Play') }
    let(:regular_performance) { regular_order.performance }
    let(:regular_order) { processed_order_for(regular_production) }

    let(:external_production) do
      production_at(venue, name: 'External Event', production_class: Production::EXTERNAL)
    end
    let(:external_order) { processed_order_for(external_production) }

    let(:conference_production) do
      production_at(venue, name: 'Conference Event', production_class: Production::CONFERENCE)
    end
    let(:conference_order) { processed_order_for(conference_production) }

    let(:annex) do
      FactoryBot.create(:location, name: 'Annex Hall', street_address: '200 Side St',
                                   city_state_zip: 'Springfield, IL 62702', pickup_point: 'front desk',
                                   doors_open_minutes_before: 15)
    end
    let(:annex_order) do
      FactoryBot.create(:visit_block, location: annex, title: 'Parking at the Annex',
                                      body: 'Park in the **north lot**.')
      FactoryBot.create(:visit_block, :seating_policy, location: annex)
      processed_order_for(production_at(FactoryBot.create(:venue, location: annex), name: 'Annex Play'))
    end

    shared_examples 'the home location visit section' do
      it 'names the home location and states its street address, not the city line' do
        section = visit_section(mail)

        expect(section).to start_with("About your visit to #{home_location.name}")
        expect(section).to include("#{home_location.name} is located at 100 Main St.")
        expect(section).not_to include('Springfield, IL 62701')
      end

      it 'puts the street address in strong, after the heading and before the first block' do
        html = mail.body.decoded

        expect(html).to include("<p class='visit-address'>#{home_location.name} is located at " \
                                '<strong>100 Main St</strong>.</p>')
        expect(html.index('About your visit to')).to be < html.index("class='visit-address'")
        expect(html.index("class='visit-address'")).to be < html.index('Getting Here')
      end

      it 'renders a text block as its title and its markdown body' do
        expect(visit_section(mail)).to include('Getting Here', 'Take the Red Line to Main St.')
        expect(mail.body.decoded).to include('<strong>Red Line</strong>')
        expect(mail.body.decoded).to include('href="https://transit.example.com/main"')
      end

      it 'renders the seating policy block with the doors time from the location' do
        section = visit_section(mail)

        expect(section).to include('Seating and Admission')
        expect(section).to include('Doors open 30 minutes before curtain time.')
      end

      it 'names the location pickup point' do
        expect(body_text(mail)).to include('will be waiting at the box office under Test Customer')
      end
    end

    describe '#ticket_confirmation' do
      context 'with a production at the home location' do
        let(:mail) { OrderMailer.ticket_confirmation(regular_order) }

        it_behaves_like 'the home location visit section'
      end

      context 'with an External production at the home location' do
        let(:mail) { OrderMailer.ticket_confirmation(external_order) }

        it_behaves_like 'the home location visit section'
      end

      describe 'the title' do
        def heading_html(mail)
          Nokogiri::HTML(mail.body.decoded).css('h1').map { |h1| h1.inner_html.squish }.grep(/\AYour tickets for/).first
        end

        before { theater.update!(theater_class: Theater::VISITING) }

        it 'names the production in italics and the presenting company after it' do
          expect(heading_html(OrderMailer.ticket_confirmation(regular_order)))
            .to eq("Your tickets for <i>Regular Play,</i> presented by #{theater.name}")
        end

        it 'names only the production for the house itself' do
          production = FactoryBot.create(:production, theater: house, venue: venue, name: 'House Play',
                                                      production_class: Production::PRIMETIME)
          order = processed_order_for(production)

          expect(heading_html(OrderMailer.ticket_confirmation(order))).to eq('Your tickets for <i>House Play</i>')
        end

        it 'shows production and company names containing markup as text' do
          theater.update!(name: 'Smith <b>& Sons</b>')
          regular_production.update!(name: 'Much <u>Ado</u>')
          html = OrderMailer.ticket_confirmation(regular_order).body.decoded

          expect(heading_html(OrderMailer.ticket_confirmation(regular_order)))
            .to eq('Your tickets for <i>Much &lt;u&gt;Ado&lt;/u&gt;,</i> presented by Smith &lt;b&gt;&amp; Sons&lt;/b&gt;')
          expect(html).not_to include('<u>Ado</u>')
          expect(html).not_to include('<b>& Sons</b>')
        end
      end

      # Conference is not a performing class, so its confirmation is the
      # generic one (use_ticket_email_templates?), which has no visit section.
      it 'sends a Conference production the generic confirmation without a visit section' do
        text = body_text(OrderMailer.ticket_confirmation(conference_order))

        expect(text).not_to include('About your visit')
        expect(text).not_to include('Seating and Admission')
      end

      ['The Annex', 'the Annex'].each do |stored|
        it "reads a location stored as #{stored.inspect} as 'the Annex' mid-sentence and 'The Annex' at sentence start" do
          the_annex = FactoryBot.create(:location, name: stored, street_address: '9 Article Ave',
                                                   pickup_point: 'front desk')
          order = processed_order_for(production_at(FactoryBot.create(:venue, location: the_annex),
                                                    name: 'Article Play'))
          mail = OrderMailer.ticket_confirmation(order)

          expect(visit_section(mail)).to start_with('About your visit to the Annex')
          expect(mail.body.decoded).to include("<p class='visit-address'>The Annex is located at " \
                                               '<strong>9 Article Ave</strong>.</p>')
        end
      end

      it 'uses the other location name, blocks and pickup point for a venue there' do
        mail = OrderMailer.ticket_confirmation(annex_order)
        section = visit_section(mail)

        expect(section).to start_with('About your visit to Annex Hall')
        expect(section).to include('Annex Hall is located at 200 Side St.')
        expect(section).to include('Parking at the Annex', 'Park in the north lot.')
        expect(section).to include('Seating and Admission', 'Doors open 15 minutes before curtain time.')
        expect(mail.body.decoded).to include('<strong>north lot</strong>')
        expect(body_text(mail)).to include('will be waiting at the front desk under Test Customer')
      end

      it 'leaves the home location blocks and address out of another location visit section' do
        section = visit_section(OrderMailer.ticket_confirmation(annex_order))

        expect(section).to be_present
        expect(section).not_to include('Getting Here')
        expect(section).not_to include('Red Line')
        expect(section).not_to include('100 Main St')
        expect(section).not_to include(home_location.name)
      end

      it 'keeps the away location full address in the sidebar as well as the visit street line' do
        mail = OrderMailer.ticket_confirmation(annex_order)

        expect(visit_section(mail)).not_to include('Springfield, IL 62702')
        expect(body_text(mail)).to include('Your performance is at:', '200 Side St, Springfield, IL 62702')
      end

      it 'omits the visit section for a location with no address and no blocks' do
        bare = FactoryBot.create(:location, name: 'Bare Hall')
        order = processed_order_for(production_at(FactoryBot.create(:venue, location: bare), name: 'Bare Play'))

        text = body_text(OrderMailer.ticket_confirmation(order))

        expect(text).not_to include('About your visit')
        expect(text).not_to include('Seating and Admission')
        expect(text).to include('will be waiting at the box office')
      end

      it 'gives a location with an address but no blocks the heading and address line only' do
        addressed = FactoryBot.create(:location, name: 'Address Hall', street_address: '300 Far St',
                                                 city_state_zip: 'Springfield, IL 62703')
        order = processed_order_for(production_at(FactoryBot.create(:venue, location: addressed),
                                                  name: 'Addressed Play'))

        mail = OrderMailer.ticket_confirmation(order)

        expect(visit_section(mail)).to start_with('About your visit to Address Hall ' \
                                                  'Address Hall is located at 300 Far St.')
        expect(mail.body.decoded).to include('<strong>300 Far St</strong>.</p>')
        expect(body_text(mail)).to include('Your performance is at:', '300 Far St, Springfield, IL 62703')
      end

      it 'omits the address line but keeps the heading when the street address is blank' do
        home_location.update!(street_address: '')

        mail = OrderMailer.ticket_confirmation(regular_order)

        expect(visit_section(mail)).to start_with("About your visit to #{home_location.name}")
        expect(mail.body.decoded).not_to include('visit-address')
        expect(visit_section(mail)).to include('Getting Here')
      end

      it 'escapes the location name and street address in the address line' do
        annex.update!(name: 'Annex <Hall>', street_address: '5 <b>Side</b> St & Rd')

        html = OrderMailer.ticket_confirmation(annex_order).body.decoded

        expect(html).to include('is located at <strong>5 &lt;b&gt;Side&lt;/b&gt; St &amp; Rd</strong>.</p>')
        expect(html).not_to include('<b>Side</b>')
      end

      it 'shows an address written into a block body in the visit section' do
        FactoryBot.create(:visit_block, location: annex, title: 'Finding Us',
                                        body: 'We are at **200 Side St**, by the river.')

        section = visit_section(OrderMailer.ticket_confirmation(annex_order))

        expect(section).to include('Finding Us', 'We are at 200 Side St, by the river.')
      end

      it 'leaves out a block limited to another venue at the same location' do
        balcony_venue = FactoryBot.create(:venue)
        FactoryBot.create(:visit_block, location: home_location, title: 'Balcony Access',
                                        body: 'Take the **east stairs**.',
                                        venue_scope: VisitBlock::SOME_VENUES, venues: [balcony_venue])

        section = visit_section(OrderMailer.ticket_confirmation(regular_order))

        expect(section).to include('Getting Here')
        expect(section).not_to include('Balcony Access')
        expect(section).not_to include('east stairs')
      end

      it 'includes a block limited to the production venue' do
        FactoryBot.create(:visit_block, location: home_location, title: 'Main Stage Access',
                                        body: 'Use the **west doors**.',
                                        venue_scope: VisitBlock::SOME_VENUES, venues: [venue])

        expect(visit_section(OrderMailer.ticket_confirmation(regular_order))).to include('Main Stage Access')
      end

      it 'renders the blocks in position order' do
        after_show = FactoryBot.create(:visit_block, location: home_location, title: 'After the Show',
                                                     body: 'Stay for a **drink**.')
        after_show.move_up!

        section = visit_section(OrderMailer.ticket_confirmation(regular_order))
        positions = ['Getting Here', 'After the Show', 'Seating and Admission'].map { |text| section.index(text) }

        expect(positions).to all(be_present)
        expect(positions).to eq(positions.sort)
      end

      it 'still includes performance details for all production types' do
        [regular_order, external_order, conference_order].each do |order|
          mail = OrderMailer.ticket_confirmation(order)

          expect(mail.subject).to include(order.performance.production.name)
          expect(mail.body.encoded).to include(order.performance.performance_date.strftime('%A, %B'))
        end
      end

      # Literal strings on purpose: pins the rendered format, so a Rails bump
      # that changes how dates and times print fails here, not in an inbox.
      it 'prints the performance date and time in the house format' do
        regular_performance.update_columns(performance_date: Date.new(2030, 10, 12), performance_time: '19:30:00')

        body = OrderMailer.ticket_confirmation(regular_order.reload).body.decoded

        expect(body).to include('Saturday, October 12')
        expect(body).to include(' 7:30 PM')
      end

      # The confirmation message is staff-editable; it was once run through
      # ERB, which executed any Ruby in it on every confirmation.
      describe 'the production confirmation message' do
        let(:probe) { Rails.root.join('tmp/erb_probe_spec.txt') }

        before { FileUtils.rm_f(probe) }
        after { FileUtils.rm_f(probe) }

        it 'never evaluates ERB tags in it' do
          message = "Hello <%= File.write(Rails.root.join('tmp', 'erb_probe_spec.txt'), 'x') %> <%= 6 * 7 %> world"
          regular_production.update!(confirmation_message: message)

          body = nil
          expect { body = OrderMailer.ticket_confirmation(regular_order).body.decoded }.not_to raise_error

          expect(File.exist?(probe)).to be(false)
          expect(body).to include('Hello')
          expect(body).not_to match(/Hello\s+42\s+world/)
          expect(body).not_to match(/Hello\s+\S*\s*42\s+world/)
        end

        it 'still renders its markdown' do
          regular_production.update!(confirmation_message: 'Bring a **bold** umbrella.')

          body = OrderMailer.ticket_confirmation(regular_order).body.decoded

          expect(body).to include('Bring a <strong>bold</strong> umbrella.')
        end
      end
    end

    describe '#performance_reminder' do
      shared_examples 'a reminder at the home location' do
        it_behaves_like 'the home location visit section'

        it 'closes with see you at the theater' do
          expect(body_text(mail)).to include('See you at the theater!')
        end
      end

      context 'with a production at the home location' do
        let(:mail) { OrderMailer.performance_reminder(regular_order, nil, nil, true) }

        it_behaves_like 'a reminder at the home location'
      end

      context 'with an External production at the home location' do
        let(:mail) { OrderMailer.performance_reminder(external_order, nil, nil, true) }

        it_behaves_like 'a reminder at the home location'
      end

      # Conference is not a performing class, so its reminder is the generic
      # one (use_ticket_email_templates?): ticket details, no visit section.
      it 'sends a Conference production the generic reminder without a visit section' do
        text = body_text(OrderMailer.performance_reminder(conference_order, nil, nil, true))

        expect(text).not_to include('About your visit')
        expect(text).not_to include('See you at the theater!')
      end

      it 'reads a location stored as "The Annex" as "the Annex" mid-sentence and "The Annex" at sentence start' do
        the_annex = FactoryBot.create(:location, name: 'The Annex', street_address: '9 Article Ave',
                                                 pickup_point: 'front desk')
        order = processed_order_for(production_at(FactoryBot.create(:venue, location: the_annex),
                                                  name: 'Article Play'))
        mail = OrderMailer.performance_reminder(order, nil, nil, true)

        expect(visit_section(mail)).to start_with('About your visit to the Annex')
        expect(mail.body.decoded).to include("<p class='visit-address'>The Annex is located at " \
                                             '<strong>9 Article Ave</strong>.</p>')
      end

      it 'uses the other location name, blocks and pickup point for a venue there' do
        mail = OrderMailer.performance_reminder(annex_order, nil, nil, true)
        section = visit_section(mail)

        expect(section).to start_with('About your visit to Annex Hall')
        expect(section).to include('Parking at the Annex')
        expect(section).to include('Annex Hall is located at 200 Side St.')
        expect(section).to include('Seating and Admission', 'Doors open 15 minutes before curtain time.')
        expect(section).not_to include('Getting Here')
        expect(section).not_to include('100 Main St')
        expect(body_text(mail)).to include('will be waiting at the front desk under Test Customer')
        expect(body_text(mail)).to include('See you at the theater!')
      end

      it 'keeps the pickup sentence but no visit section for a location with no address and no blocks' do
        bare = FactoryBot.create(:location, name: 'Bare Hall')
        order = processed_order_for(production_at(FactoryBot.create(:venue, location: bare), name: 'Bare Play'))

        text = body_text(OrderMailer.performance_reminder(order, nil, nil, true))

        expect(text).not_to include('About your visit')
        expect(text).to include('will be waiting at the box office under Test Customer')
        expect(text).to include('See you at the theater!')
      end

      it 'gives a location with an address but no blocks the heading and address line' do
        addressed = FactoryBot.create(:location, name: 'Address Hall', street_address: '300 Far St',
                                                 city_state_zip: 'Springfield, IL 62703')
        order = processed_order_for(production_at(FactoryBot.create(:venue, location: addressed),
                                                  name: 'Addressed Play'))

        mail = OrderMailer.performance_reminder(order, nil, nil, true)

        expect(visit_section(mail)).to start_with('About your visit to Address Hall ' \
                                                  'Address Hall is located at 300 Far St.')
        expect(body_text(mail)).to include('See you at the theater!')
      end

      it 'states the street address in strong between the heading and the first block' do
        html = OrderMailer.performance_reminder(regular_order, nil, nil, true).body.decoded

        expect(html).to include('is located at <strong>100 Main St</strong>.</p>')
        expect(html.index('About your visit to')).to be < html.index("class='visit-address'")
        expect(html.index("class='visit-address'")).to be < html.index('Getting Here')
      end

      it 'omits the address line but keeps the heading when the street address is blank' do
        home_location.update!(street_address: nil)

        mail = OrderMailer.performance_reminder(regular_order, nil, nil, true)

        expect(visit_section(mail)).to include("About your visit to #{home_location.name}", 'Getting Here')
        expect(mail.body.decoded).not_to include('visit-address')
      end

      it 'still includes essential performance information for all production types' do
        [regular_order, external_order, conference_order].each do |order|
          mail = OrderMailer.performance_reminder(order, nil, nil, true)
          time_format = order.performance.performance_time.strftime('%l:%M').strip

          expect(mail.subject).to include(order.performance.production.name)
          expect(mail.body.encoded).to match(/#{time_format}\s*(AM|PM)/i)
        end
      end
    end

    describe 'admission-aware ticket emails' do
      let(:stream_note) { 'Stream link: https://stream.example.com/watch' }

      def add_virtual_tickets(order, count, holds_seats: false)
        stream_class = FactoryBot.create(:ticket_class, production: order.performance.production,
                                                        class_code: 'STRM', holds_seats: holds_seats,
                                                        admission: 'virtual', purchase_email_annotation: stream_note)
        FactoryBot.create(:ticket_class_allocation, performance: order.performance, ticket_class: stream_class,
                                                    ticket_limit: 10)
        FactoryBot.create(:ticket_line_item, ticket_class: stream_class, ticket_count: count, order: order)
        order.reload
      end

      def text_of(mail)
        Nokogiri::HTML(mail.body.decoded).text.squish
      end

      let(:virtual_order) do
        order = regular_order
        order.ticket_line_items.each(&:destroy)
        add_virtual_tickets(order.reload, 2)
      end

      let(:mixed_order) { add_virtual_tickets(regular_order, 1) }

      let(:drink_note) { 'Includes one drink (beer/wine/cocktail) at our bar' }

      # Two seats, plus a drink voucher (an in-person add-on that doesn't hold a
      # seat, so never counted) and a stream (virtual, counted).
      let(:drink_and_stream_order) do
        drink_class = FactoryBot.create(:ticket_class, production: regular_production,
                                                       class_code: 'DRNK', holds_seats: false,
                                                       admission: 'in_person', purchase_email_annotation: drink_note)
        FactoryBot.create(:ticket_class_allocation, performance: regular_performance, ticket_class: drink_class,
                                                    ticket_limit: 10)
        FactoryBot.create(:ticket_line_item, ticket_class: drink_class, ticket_count: 1, order: regular_order)
        add_virtual_tickets(regular_order, 1)
      end

      describe '#ticket_confirmation' do
        it 'keeps the box office line, visit block and late-seating note for in-person orders' do
          regular_production.update!(allow_late_seating: false)
          text = text_of(OrderMailer.ticket_confirmation(regular_order))

          expect(text).to include('will be waiting at the box office under Test Customer')
          expect(text).to include("About your visit to #{home_location.name}")
          expect(text).to include('there is no late seating available for this performance.')
          expect(text).not_to include('virtual ticket')
        end

        it 'drops pickup and visit copy for a virtual-only order and points to the stream notes' do
          regular_production.update!(allow_late_seating: false)
          text = text_of(OrderMailer.ticket_confirmation(virtual_order))

          expect(text).to include('Your 2 virtual tickets for Regular Play')
          expect(text).to include('Access details are in the notes about your order below.')
          expect(text).to include(stream_note)
          expect(text).not_to include('box office')
          expect(text).not_to include('About your visit')
          expect(text).not_to include('is located at')
          expect(text).not_to include('0 tickets')
          expect(text).not_to include('no late seating')
        end

        it 'gives a mixed order both summaries and the visit block, with the charge sentence once' do
          text = text_of(OrderMailer.ticket_confirmation(mixed_order))

          expect(text).to include('will be waiting at the box office')
          expect(text).to include('Your 1 virtual ticket for Regular Play')
          expect(text).to include("About your visit to #{home_location.name}")
          expect(text).to include(stream_note)
          expect(text.scan('the total charge was').size).to be <= 1
          expect(text).not_to include('Access details are in the notes')
        end

        it 'counts seats and virtual tickets but not a non-seat drink add-on in the ticket total' do
          text = text_of(OrderMailer.ticket_confirmation(drink_and_stream_order))

          expect(text).to include('We have 3 tickets reserved for Regular Play')
          expect(text).to include('Your 2 tickets will be waiting at the box office')
          expect(text).not_to match(/\b4 tickets\b/)
          expect(text).to include(drink_note)
          expect(text).to include('Your 1 virtual ticket for Regular Play')
          expect(text).to include(stream_note)
        end

        it 'does not count an other-class reservation, even one that holds a seat' do
          tablet = FactoryBot.create(:ticket_class, production: regular_production, class_code: 'TABL',
                                                    holds_seats: true, admission: 'other')
          FactoryBot.create(:ticket_class_allocation, performance: regular_performance, ticket_class: tablet,
                                                      ticket_limit: 10)
          FactoryBot.create(:ticket_line_item, ticket_class: tablet, ticket_count: 1, order: regular_order)
          text = text_of(OrderMailer.ticket_confirmation(regular_order.reload))

          expect(text).to include('We have 2 tickets reserved for Regular Play')
          expect(text).to include('Your 2 tickets will be waiting at the box office')
          expect(text).not_to include('3 tickets')
        end

        it 'drops the ticket count for an order of only non-seat add-ons' do
          regular_order.ticket_line_items.each { |tli| tli.ticket_class.update!(holds_seats: false) }
          text = text_of(OrderMailer.ticket_confirmation(regular_order.reload))

          expect(text).to include('Your order is confirmed for Regular Play')
          expect(text).to include('Your tickets will be waiting at the box office')
          expect(text).not_to include('0 tickets')
          expect(text).not_to include('We have')
        end

        it 'counts a seat-holding virtual ticket once in the ticket total' do
          text = text_of(OrderMailer.ticket_confirmation(add_virtual_tickets(regular_order, 1, holds_seats: true)))

          expect(text).to include('We have 3 tickets reserved for Regular Play')
          expect(text).to include('Your 2 tickets will be waiting at the box office')
          expect(text).not_to match(/\b4 tickets\b/)
          expect(text).to include('Your 1 virtual ticket for Regular Play')
        end
      end

      describe '#performance_reminder' do
        it 'keeps the in-person reminder copy' do
          text = text_of(OrderMailer.performance_reminder(regular_order, nil, nil, true))

          expect(text).to include('Just a reminder, you have')
          expect(text).to include('box office')
          expect(text).to include('See you at the theater!')
        end

        it 'reminds a virtual-only order about the stream without pickup or visit copy' do
          regular_production.update!(allow_late_seating: false)
          text = text_of(OrderMailer.performance_reminder(virtual_order, nil, nil, true))

          expect(text).to include('Just a reminder: the stream is at')
          expect(text).to include(stream_note)
          expect(text).not_to include('box office')
          expect(text).not_to include('About your visit')
          expect(text).not_to include('See you at the theater')
          expect(text).not_to include('0 tickets')
          expect(text).not_to include('no late seating')
        end

        it 'gives a mixed order both summaries and the visit block' do
          text = text_of(OrderMailer.performance_reminder(mixed_order, nil, nil, true))

          expect(text).to include('Just a reminder, you have')
          expect(text).to include('You also have 1 virtual ticket for this performance.')
          expect(text).to include("About your visit to #{home_location.name}")
          expect(text).to include('See you at the theater!')
        end

        it 'counts seats and virtual tickets but not a non-seat drink add-on in the ticket total' do
          text = text_of(OrderMailer.performance_reminder(drink_and_stream_order, nil, nil, true))

          expect(text).to include('Just a reminder, you have 3 tickets at')
          expect(text).not_to match(/\b[24] tickets\b/)
          expect(text).to include(drink_note)
          expect(text).to include('You also have 1 virtual ticket for this performance.')
          expect(text).to include(stream_note)
        end

        it 'drops the ticket count for an order of only non-seat add-ons' do
          regular_order.ticket_line_items.each { |tli| tli.ticket_class.update!(holds_seats: false) }
          text = text_of(OrderMailer.performance_reminder(regular_order.reload, nil, nil, true))

          expect(text).to include('Just a reminder, your order is for')
          expect(text).not_to include('0 tickets')
        end

        it 'counts a seat-holding virtual ticket once in the ticket total' do
          order = add_virtual_tickets(regular_order, 1, holds_seats: true)
          text = text_of(OrderMailer.performance_reminder(order, nil, nil, true))

          expect(text).to include('Just a reminder, you have 3 tickets at')
          expect(text).not_to match(/\b4 tickets\b/)
        end
      end
    end

    describe 'special features' do
      def text_of(mail)
        Nokogiri::HTML(mail.body.decoded).text.squish
      end

      def with_feature(**attrs)
        feature = SpecialFeature.create!({ short_name: 'Captioned', status: SpecialFeature::ACTIVE,
                                           description: 'Web: reserve a tablet on the purchase page.' }.merge(attrs))
        regular_performance.special_features << feature
        regular_order.reload
      end

      it "shows a canned feature's Custom Email text instead of its description" do
        order = with_feature(email_description: 'Email: captions are shown on the house screens.')
        text = text_of(OrderMailer.ticket_confirmation(order))

        expect(text).to include('Email: captions are shown on the house screens.')
        expect(text).not_to include('Web: reserve a tablet')
      end

      it 'falls back to the description when the feature has no Custom Email text' do
        text = text_of(OrderMailer.ticket_confirmation(with_feature))

        expect(text).to include('Web: reserve a tablet on the purchase page.')
      end

      it 'leaves inactive features out of the email while they stay on the performance' do
        order = with_feature(email_description: 'Email: captions are shown on the house screens.')
        SpecialFeature.find_by!(short_name: 'Captioned').update!(status: SpecialFeature::INACTIVE)
        text = text_of(OrderMailer.ticket_confirmation(order.reload))

        expect(regular_performance.special_features.count).to eq(1)
        expect(text).not_to include('captions are shown')
        expect(text).not_to include('reserve a tablet')
      end

      it "still shows the performance's custom email text when its only feature is inactive" do
        order = with_feature
        SpecialFeature.find_by!(short_name: 'Captioned').update!(status: SpecialFeature::INACTIVE)
        regular_performance.update!(special_feature_email_markdown: 'Post-show talkback with the cast.')
        text = text_of(OrderMailer.ticket_confirmation(order.reload))

        expect(text).to include('Post-show talkback with the cast.')
        expect(text).not_to include('reserve a tablet')
      end

      it 'shows custom feature text on its own, with no canned features attached' do
        regular_performance.update!(special_feature_display_markdown: 'Opening night party after the show.')
        text = text_of(OrderMailer.ticket_confirmation(regular_order.reload))

        expect(text).to include('Opening night party after the show.')
      end

      it 'uses the Custom Email text in the reminder too' do
        order = with_feature(email_description: 'Email: captions are shown on the house screens.')
        text = text_of(OrderMailer.performance_reminder(order, nil, nil, true))

        expect(text).to include('Email: captions are shown on the house screens.')
        expect(text).not_to include('Web: reserve a tablet')
      end
    end

    describe '"Also playing" sidebar' do
      def eligible_production(**attrs)
        FactoryBot.create(:production, {
          theater: theater,
          venue: venue,
          status: Production::ACTIVE,
          production_class: Production::PRIMETIME,
          opening_at: Date.current,
          first_preview_at: Date.current,
          closing_at: Time.now.end_of_week + 2.weeks
        }.merge(attrs))
      end

      it 'renders an active festival once, linking to its landing page when enabled' do
        festival = FactoryBot.create(:festival, status: Festival::ACTIVE, landing_page_enabled: true,
                                                url_name: 'fringe-fest')
        first_member = eligible_production(festival: festival)
        eligible_production(festival: festival)

        mail = OrderMailer.ticket_confirmation(regular_order)

        expect(mail.body.encoded.scan(festival.name).size).to eq(1)
        expect(mail.body.encoded).not_to include(first_member.name)
        expect(mail.body.encoded).to include('/festivals/fringe-fest')
      end

      it 'links to the box office anchor when the landing page is disabled' do
        festival = FactoryBot.create(:festival, status: Festival::ACTIVE, landing_page_enabled: false)
        eligible_production(festival: festival)
        eligible_production(festival: festival)

        mail = OrderMailer.ticket_confirmation(regular_order)

        expect(mail.body.encoded.scan(festival.name).size).to eq(1)
        expect(mail.body.encoded).to include("/productions/box_office")
        expect(mail.body.encoded).to include("festival-#{festival.id}")
      end

      it 'names the location in the heading when every show listed is there' do
        regular_order
        eligible_production(name: 'Next Door Play')

        text = body_text(OrderMailer.ticket_confirmation(regular_order))

        expect(text).to include("Also playing at #{home_location.name}…")
        expect(text).to include('Next Door Play')
      end

      it 'uses the plain heading and says where a show elsewhere is' do
        regular_order
        eligible_production(name: 'Next Door Play')
        eligible_production(name: 'Touring Play', venue: FactoryBot.create(:venue, location: annex))

        text = body_text(OrderMailer.ticket_confirmation(regular_order))

        expect(text).to include('Also playing…')
        expect(text).not_to include('Also playing at')
        expect(text).to include('Touring Play')
        expect(text).to include("at #{annex.name}")
      end

      describe 'where the producing theater is named like the location' do
        let(:same_named_location) { FactoryBot.create(:location, name: 'The House Theater') }
        let(:same_named_venue) { FactoryBot.create(:venue, location: same_named_location) }

        # The text of the one sidebar cell that carries the production's name.
        def entry_text(mail, production_name)
          cell = Nokogiri::HTML(mail.body.decoded).css('td.panel').find do |td|
            td.css('.production_name').text.squish == production_name
          end
          cell&.text.to_s.squish
        end

        it 'omits the location line for the default theater at a location of the same name' do
          annex_order
          eligible_production(name: 'Own Name Play', theater: house, venue: same_named_venue)

          text = entry_text(OrderMailer.ticket_confirmation(annex_order), 'Own Name Play')

          expect(text).to include('Own Name Play')
          expect(text.scan('House Theater').size).to eq(1)
          expect(text).not_to include(' at ')
        end

        it 'still says where a differently named company plays at that location' do
          annex_order
          eligible_production(name: 'Own Name Play', theater: house, venue: same_named_venue)
          other = FactoryBot.create(:theater, name: 'Other Company')
          eligible_production(name: 'Guest Play', theater: other, venue: same_named_venue)

          text = entry_text(OrderMailer.ticket_confirmation(annex_order), 'Guest Play')

          expect(text).to include('Other Company')
          expect(text).to include("at #{same_named_location.name_in_sentence}")
        end
      end

      it 'renders nothing, not even the heading, when there is nothing to list' do
        text = body_text(OrderMailer.ticket_confirmation(regular_order))

        expect(text).not_to include('Also playing')
      end
    end

    describe 'sidebar address' do
      it 'names a non-home location and its address instead of the house address' do
        text = body_text(OrderMailer.ticket_confirmation(annex_order))

        expect(text).to include('Your performance is at:')
        expect(text).to include("Your performance is at: #{annex.name} 200 Side St, Springfield, IL 62702")
        expect(text).not_to include('Real World:')
      end

      it 'names a non-home location with no address without a dangling address line' do
        annex.update!(street_address: nil, city_state_zip: nil)

        text = body_text(OrderMailer.ticket_confirmation(annex_order))

        expect(text).to include("Your performance is at: #{annex.name}")
        expect(text).not_to include('Real World:')
      end

      it 'keeps the house address for an order at the home location' do
        text = body_text(OrderMailer.ticket_confirmation(regular_order))

        expect(text).to include('Real World: 100 Main St, Springfield, IL 62701')
        expect(text).not_to include('Your performance is at:')
      end

      it 'renders the sidebar of a membership confirmation, which has no performance' do
        membership_order = FactoryBot.create(:membership_order)

        text = body_text(OrderMailer.membership_confirmation(membership_order))

        expect(text).to include('Real World: 100 Main St, Springfield, IL 62701')
        expect(text).not_to include('Your performance is at:')
      end

      it 'renders the sidebar of a flex pass confirmation, which has no performance' do
        flex_pass_order = FactoryBot.create(:flex_pass_order)

        text = body_text(OrderMailer.flexpass_confirmation(flex_pass_order))

        expect(text).to include('Real World: 100 Main St, Springfield, IL 62701')
        expect(text).not_to include('Your performance is at:')
      end
    end
  end
  describe 'presenter-aware follow-ups and transactional emails' do
    let!(:house) { FactoryBot.create(:theater, name: 'House Theater') }
    let(:address) { FactoryBot.create(:address, email: 'patron@example.com') }
    let(:venue) { FactoryBot.create(:venue) }
    let(:payment_type) { FactoryBot.create(:cash_payment_type) }
    let(:producing_theater) { FactoryBot.create(:theater) }
    let(:visiting_theater) { FactoryBot.create(:theater, theater_class: Theater::VISITING) }

    def order_for(theater, follow_up_message_2: nil)
      production = FactoryBot.create(:production,
                                     theater: theater,
                                     venue: venue,
                                     production_class: Production::PRIMETIME,
                                     follow_up_message_2: follow_up_message_2)
      performance = FactoryBot.create(:performance, production: production)
      FactoryBot.create(:ticket_order, :for_a_pair_of_tickets,
                        performance: performance,
                        address: address,
                        payment_type: payment_type)
    end

    describe '#standard_followup' do
      context 'for a default (producing) theater' do
        let(:order) { order_for(producing_theater) }

        it 'keeps the personal letter: sent by the artistic director with the current subject' do
          mail = OrderMailer.standard_followup(order)
          expect(mail.from).to eq(['director@yourtheater.org'])
          expect(mail.subject).to eq('Nice to see you again')
        end

        it 'keeps the letter sections and renders the shared survey prompt' do
          body = OrderMailer.standard_followup(order).body.decoded
          expect(body).to include('Tell us about it')
          expect(body).to include('Stay in touch')
          expect(body).to include('Tell us what you thought of')
          expect(body).to include('fill out a brief survey')
          expect(body).not_to include("A note from #{house.name}")
        end

        it 'does not place a virtual-only patron at the theater' do
          order.ticket_line_items.each { |tli| tli.ticket_class.update!(admission: 'virtual') }
          body = OrderMailer.standard_followup(order.reload).body.decoded

          expect(body).to include('We hope you enjoyed the performance')
          expect(body).not_to include('here at the theater')
          expect(body).to include('about your experience with')
          expect(body).not_to include('in our home here')
        end

        it 'invites an in-person patron to describe their experience in the house' do
          body = OrderMailer.standard_followup(order).body.decoded

          expect(body).to include('about your experience in our home here at')
        end
      end

      context 'for a visiting theater' do
        let(:order) { order_for(visiting_theater, follow_up_message_2: 'A word from **the visiting company**') }

        it 'is sent by the box office with a show-centered subject' do
          mail = OrderMailer.standard_followup(order)
          expect(mail.from).to eq(['boxoffice@yourtheater.org'])
          expect(mail.subject).to eq("Thanks for coming to #{order.performance.production.name}")
        end

        it 'leads with the presenting company message, then the survey, then the host callout' do
          body = OrderMailer.standard_followup(order).body.decoded
          expect(body).to include('the visiting company')
          expect(body).to include("A note from #{house.name}")
          expect(body).to include('Stay in touch')
          expect(body).to include('Test Director')
          custom_at  = body.index('the visiting company')
          survey_at  = body.index('Tell us what you thought of')
          callout_at = body.index("A note from #{house.name}")
          expect(custom_at).to be < survey_at
          expect(survey_at).to be < callout_at
        end

        it 'falls back to a neutral thanks when the company wrote no message' do
          plain_order = order_for(visiting_theater)
          body = OrderMailer.standard_followup(plain_order).body.decoded
          expect(body).to include('We hope you enjoyed the performance')
          expect(body).not_to include('We hope you had a good time here at the theater')
        end
      end
    end

    describe '#first_time_followup' do
      it 'no longer generates a special offer' do
        order = order_for(producing_theater)
        expect { OrderMailer.first_time_followup(order).message }.not_to change(SpecialOffer, :count)
      end

      it 'keeps the personal letter for producing theaters' do
        mail = OrderMailer.first_time_followup(order_for(producing_theater))
        expect(mail.from).to eq(['director@yourtheater.org'])
        expect(mail.subject).to eq("Thanks for coming to #{house.name}")
      end

      it 'sends the box office version with the welcome pitch in the host callout for visiting theaters' do
        order = order_for(visiting_theater)
        mail = OrderMailer.first_time_followup(order)
        expect(mail.from).to eq(['boxoffice@yourtheater.org'])
        expect(mail.subject).to eq("Thanks for coming to #{order.performance.production.name}")
        body = mail.body.decoded
        expect(body).to include("A note from #{house.name}")
        expect(body).to include("welcome you to #{house.name}")
      end
    end

    describe '#member_followup' do
      it 'preserves the current editorial format even for visiting theaters' do
        order = order_for(visiting_theater)
        mail = OrderMailer.member_followup(order)
        expect(mail.from).to eq(['director@yourtheater.org'])
        expect(mail.subject).to eq("Thanks for coming to #{order.performance.production.name}")
        body = mail.body.decoded
        expect(body).to include('As a member')
        expect(body).to include('Tell us what you thought of')
        expect(body).not_to include("A note from #{house.name}")
      end
    end

    describe 'presenter identity on transactional emails' do
      it 'features the presenting company on confirmations for visiting theaters' do
        order = order_for(visiting_theater)
        body = OrderMailer.ticket_confirmation(order).body.decoded
        expect(body).to include('Presented by')
        expect(body).to include(visiting_theater.name)
      end

      it 'does not add a presenter block for producing theaters' do
        order = order_for(producing_theater)
        body = OrderMailer.ticket_confirmation(order).body.decoded
        expect(body).not_to include('Presented by')
      end

      it 'features the presenting company on reminders for visiting theaters' do
        order = order_for(visiting_theater)
        body = OrderMailer.performance_reminder(order, nil, nil, true).body.decoded
        expect(body).to include('Presented by')
        expect(body).to include(visiting_theater.name)
      end
    end
  end

  describe '#membership_confirmation' do
    let(:membership_order) { FactoryBot.create(:membership_order) }
    let(:offer) { membership_order.membership.membership_offer }

    it "renders the offer's confirmation email text as markdown, passing embedded HTML through" do
      offer.update!(email_html: "Welcome!\n\n**Bring a friend.**\n<ol>\n  <li>Unlimited plays</li>\n</ol>")

      body = OrderMailer.membership_confirmation(membership_order).body.decoded

      expect(body).to include('<p>Welcome!</p>')
      expect(body).to include('<strong>Bring a friend.</strong>')
      expect(body).to include('<li>Unlimited plays</li>')
    end

    # The gift paragraph called a nonexistent Order#gift_recipient, so every
    # gift membership confirmation raised NoMethodError.
    it 'renders a gift confirmation naming the recipient' do
      membership_order.update!(gift: true, recipient_name: 'Gil Giftee', gift_date: Date.current + 7)

      body = OrderMailer.membership_confirmation(membership_order).body.decoded

      expect(body).to include('for Gil Giftee.')
      expect(body).to include('Gil Giftee will be able to use')
      expect(body).to include(membership_order.membership.member_code)
    end

    it 'tells a one-time member when the membership ends instead of offering subscription management' do
      membership_order.membership.update!(expires_on: Date.new(2027, 10, 6))

      body = OrderMailer.membership_confirmation(membership_order).body.decoded

      expect(body).to include('runs through October 06, 2027')
      expect(body).to include('will not renew')
      expect(body).not_to include('Manage your subscription')
    end

    it 'tells a one-time gift buyer when the gift ends' do
      membership_order.update!(gift: true, recipient_name: 'Gil Giftee', gift_date: Date.current + 7)
      membership_order.membership.update!(expires_on: Date.new(2027, 10, 13))

      body = OrderMailer.membership_confirmation(membership_order).body.decoded

      expect(body).to include('This gift membership runs through October 13, 2027 and does not renew.')
    end
  end
end
