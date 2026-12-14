class SampleOrderBuilder
  # Curtain for the sample performance, as the admin form submits it. A bare
  # time-of-day string is cast as a wall-clock time, the way real performances
  # are stored; a Time.zone value would be shifted into the process's zone on
  # save (default_timezone :local) and print as another hour.
  SAMPLE_PERFORMANCE_TIME = '19:30'.freeze

  # overrides: { ticket_class_attrs:, performance_attrs: }, merged into the
  # sample ticket class and performance so a sample can preview a draft of
  # either (SampleEmails::*), and digital_ticket: true for a digital-ticket
  # order. A positional hash, not keywords, so callers can keep passing
  # production_attrs without braces.
  def self.with_sample_order(theater, recipient_email, production_attrs = {}, overrides = {})
    ActiveRecord::Base.transaction do
      order = build_sample_order(theater, recipient_email, production_attrs, **overrides)
      yield order
      raise ActiveRecord::Rollback
    end
  end

  def self.build_sample_order(theater, recipient_email, production_attrs,
                              ticket_class_attrs: {}, performance_attrs: {}, digital_ticket: false)
    production = Production.new(
      theater: theater,
      name: production_attrs[:name].presence || 'Sample Production',
      confirmation_message: production_attrs[:confirmation_message],
      follow_up_message_2: production_attrs[:follow_up_message_2],
      # The follow-up e-mail asks the production for these, falling back to the
      # house-wide links in server.yml. Leaving them off the sample production
      # previewed the house links no matter what the production had set.
      survey_link: production_attrs[:survey_link],
      mailing_list_link: production_attrs[:mailing_list_link],
      production_code: "SMP#{SecureRandom.hex(2).upcase}",
      production_class: production_attrs[:production_class].presence || Production::PRIMETIME,
      allow_late_seating: production_attrs[:allow_late_seating],
      status: Production::ACTIVE,
      season: Date.current.year.to_s,
      venue_id: production_attrs[:venue_id],
      capacity: 100
    )
    production.save!(validate: false)

    ticket_class = TicketClass.create!(
      production: production,
      class_code: 'GEN',
      class_name: 'General Admission',
      ticket_price: 35.00,
      ticket_type: TicketClass::TICKET_TYPES.first,
      web_visible: true,
      **ticket_class_attrs
    )

    performance = Performance.new(
      production: production,
      performance_date: 1.week.from_now.to_date,
      performance_time: SAMPLE_PERFORMANCE_TIME,
      performance_code: "#{production.production_code}01",
      status: Performance::ACTIVE,
      suppress_notification: false,
      **performance_attrs
    )
    performance.save!(validate: false)

    TicketClassAllocation.create!(
      performance: performance,
      ticket_class: ticket_class,
      available: true
    )

    address = Address.create!(full_name: 'Sample Customer', email: recipient_email)

    order = TicketOrder.new(
      address: address,
      performance: performance,
      status: Order::NEW,
      payment_type: PaymentType.first
    )
    order.do_not_create_tasks = true
    order.save!(validate: false)

    TicketLineItem.create!(
      order: order,
      ticket_class: ticket_class,
      ticket_count: 2
    )

    CashPayment.create!(
      order: order,
      amount: 70.00,
      payment_type: CashPaymentType.first || PaymentType.first,
      number_of_tickets: 2
    )

    order.update_column(:status, Order::PROCESSED)
    order.reload
    digital_ticket ? make_digital(order) : order
  end

  # Chosen once the order has its in-person tickets, so DigitalTicketable's
  # rule (venue offers it, someone attends in person) keeps the choice and
  # issues a ticket token. A venue without a digital ticket block leaves the
  # order a pickup order.
  def self.make_digital(order)
    order.digital_ticket = true
    order.save!(validate: false)
    order.reload
  end
end
