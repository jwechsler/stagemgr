class Ability
  include CanCan::Ability

  def initialize(user)
    alias_action :create, :new, to: :make
    alias_action :read, :make, :update, :edit, to: :cru
    # Seat map editor: whoever may create/update a seat map (:cru) may use the
    # graphical editor (page, data load, and batch save). Note: CanCan forbids
    # aliasing to a real action name like :update, so extend :cru instead.
    alias_action :editor, :editor_data, :bulk_update_seats, to: :cru
    alias_action :attended_dump, :daily_box_office_receipts, :fulfill_tickets, :ticket_printer_status,
                 :donations_total, :membership_export, :flex_pass_patron_report, :first_time_attendees,
                 :trg_dump,
                 to: :box_office_reports
    alias_action :donation_dump, :production_sales_by_performance, :order_dump, :royalty_report,
                 to: :show_reports
    alias_action :house_management_seating, to: :house_management_reports
    alias_action :flexpass_sales, :weekly_box_office, to: :reconciliation_reports
    alias_action :membership_usage, to: :membership_reports
    alias_action :autocomplete_service_item_template_name, to: :modify_service_items
    # The order page's Fulfill without printing: whoever may fulfill an order.
    alias_action :fulfill_without_printing, to: :fulfill

    # Buying a pass on the public site: any visitor, for offers on public sale.
    # Reading offers in the admin area is granted separately below.
    can :purchase, FlexPassOffer, on_sale_to_public: true

    return if user.nil?

    # The user's one role; every tier boundary below reads it from here.
    role = user.permission_level

    # A stored file (report or import) belongs to the user who made it.
    can :download, FileStore, user_id: user.id

    signed_in_rules(role)
    if role == User::THEATERUSER
      theater_user_rules(user)
      return
    end
    staff_order_and_patron_rules

    # below is for box office staff
    can %i[read update], Order
    can %i[cancel cru], FlexPassOrder
    can %i[manage duplicate create delete release_held_seats email_attendees], Performance
    can :read, Address
    can :merge, Address # the patron list's Merge Selected
    can %i[read create edit update duplicate send_sample_confirmation send_sample_followup], Production
    can :preview, :markdown # the live preview under every markdown-enabled admin field
    can :view_system_options, UserSession
    can :read, PaymentType
    can :manage, Theater
    cannot :destroy, Theater # admins only (granted below)
    can [:manage], DonationOrder

    can %i[unclaimed fulfill_selected], Order
    can :swipe_card, Order
    can %i[swipe_card confirm_credit_card hold mark_unclaimed], TicketOrder
    # The order page's Issue Digital Ticket / Issue Paper Ticket links.
    can %i[issue_digital_ticket issue_paper_ticket], TicketOrder
    can %i[fulfill read], [Order, TicketOrder, FlexPassOrder, MembershipOrder]
    can :confirm_credit_card, [Order, TicketOrder, FlexPassOrder, MembershipOrder]
    can :cru, FlexPassOrder
    can :manage, TicketClass
    can :manage, FlexPassOffer
    cannot :bulk_update, FlexPassOffer # Make Active/Inactive on a selection: admins only (granted below)
    can %i[read cru], Festival
    can :view_email, Address
    can %i[box_office_reports house_management_reports membership_reports reconciliation_reports], Report
    can %i[create read reactivate cancel update_seating], MembershipOrder
    # Membership offers are administrator-managed: box office staff read them
    # and create orders only (:read granted below with the other offer reads)
    # Individual memberships (including staff-issued "library pass" timed
    # memberships) are managed directly by box office staff and admins.
    can :manage, Membership
    can :manage, SpecialFeature
    can :manage, SpecialOffer
    can :cru, DonationOrder
    can %i[read cru mailing_cards], FileStore
    can :read, MembershipOffer
    can :read, FlexPassOffer
    can %i[cancel reprint refund sell_past_performances order_anytime], [Order, TicketOrder]
    # Admins only (granted below). Must follow the Order rule above, which
    # covers every kind of order. Check :refund on an order, not on the Order
    # class: CanCan applies this `cannot` to the parent class too.
    cannot :refund, DonationOrder
    can :exchange, TicketOrder
    can :add_to, TicketOrder # Add to Order: same staff who may exchange
    can :review, Order # fixes on an order flagged for review: same staff who may exchange
    can %i[split finalize_split], TicketOrder
    can :convert_to_donation, TicketOrder
    # Box office staff read venues and locations (seat maps, email previews,
    # links from other pages); only admins configure them (granted below).
    can :read, [Venue, Location]
    # Options > Building > Scanner devices: pair, rename, assign a venue and
    # revoke usher phones. No destroy: devices are kept for the scan log.
    can %i[read create update pair revoke], ScannerDevice
    can :manage, VisitBlock
    can :cru, ServiceItemTemplate
    can :cru, SeatMap
    can :read, :import_operations
    can :modify_service_items, Order
    can :process_orders_in_season_seating, TicketOrder

    return if role == User::BOXOFFICE

    # below is for admins
    can :perform_analysis, Analysis
    can :analyze_passes, Analysis # the Pass Sales tab (membership analysis)
    can :manage, MembershipOffer
    can :manage, Festival
    can :lgl_sync, Address
    can :manage, :lgl_sync # Admin > Little Green Light sync status page and run-now buttons
    can :destroy, SeatMap
    can :destroy, Theater
    can :destroy, Production
    can :manage, PaymentType
    can [:refund], [Order, DonationOrder]
    can :manage_system_options, UserSession
    can [:delete], [TicketOrder, DonationOrder, FlexPassOrder, MembershipOrder]
    can :manage, User
    can :manage, MembershipOffer
    can %i[membership_reports fulfill_donations mine_customer_data], Report
    can :manage, DefaultTicketClass
    can :manage, ResourcedTicketClass
    can :bulk_update, FlexPassOffer
    can :cru, [Venue, Location]
  end

  private

  # What every signed-in user may do whatever their role. These are checked on
  # the class, so they say that the user may use the feature at all; which
  # records it works on is decided by the rules on records further down and by
  # the controllers.
  def signed_in_rules(role)
    can :seat_unlimited, SeatAssignment
    can :view_backend_classes, TicketClassAllocation
    can %i[create hold_existing new_for_production], TicketOrder
    can %i[autocomplete_production_production_code
           autocomplete_performance_performance_code
           autocomplete_ticket_line_item_ticket_class_code
           autocomplete_special_offer_special_offer_code],
        TicketOrder
    can %i[autocomplete_address autocomplete_tag], Address
    can :read, Festival
    can %i[read show_reports], Report
    can :perform_analysis, Analysis unless role == User::BOXOFFICE
  end

  # A theater user works with the records of the theaters they belong to and
  # with nothing else. A user with no theaters matches no record.
  def theater_user_rules(user)
    theater_ids = user.theater_ids
    own = { theater_id: theater_ids }

    can :read, Theater, id: theater_ids
    can :read, Production, own
    can %i[read seating_quickview], Performance, production: own

    # Ticket orders for their productions, and donations credited to one of
    # their theaters. Pass and membership orders are for staff.
    can %i[read update update_notes set_wheelchair cancel_held_during_seating resend_confirmation], TicketOrder, own
    can %i[read update_notes], DonationOrder, own

    # Pass offers that can only be redeemed at one of their theaters. Pass
    # codes and pass holders (:view_passes) are for staff.
    can :read, FlexPassOffer, theater_id: theater_ids, exclude_theater: false

    theater_user_patron_rules(user, theater_ids)
  end

  # Their patrons: anyone with a ticket or donation order at one of their
  # theaters or a tag belonging to one of them. A pass or membership order
  # does not make its buyer a theater's patron, even when it carries a theater
  # (see Order::THEATER_USER_ORDER_TYPES). Written as SQL because the two has-many
  # conditions as hashes would be joined and OR-ed in one query, which can use
  # an index on neither table. Two IN subqueries, not one over a UNION: MySQL
  # runs a UNION subquery once per patron row, and can run each of these once
  # per query. The block on the rule is the same test for one record.
  PATRON_OF_THEATERS_SQL =
    '(addresses.id IN (SELECT orders.address_id FROM orders ' \
    'WHERE orders.theater_id IN (?) AND orders.type IN (?)) ' \
    'OR addresses.id IN (SELECT address_tags.address_id FROM address_tags WHERE address_tags.theater_id IN (?)))'.freeze
  private_constant :PATRON_OF_THEATERS_SQL

  def theater_user_patron_rules(user, theater_ids)
    order_types = Order::THEATER_USER_ORDER_TYPES
    can %i[read update], Address, [PATRON_OF_THEATERS_SQL, theater_ids, order_types, theater_ids] do |address|
      address.orders.exists?(theater_id: theater_ids, type: order_types) ||
        address.address_tags.exists?(theater_id: theater_ids)
    end

    # Donor information belongs to the default theater: only its own users see
    # it, whatever class their other theaters have.
    default_theater_id = Theater.default_theater&.id
    can :view_donor_info, Address if default_theater_id && theater_ids.include?(default_theater_id)
    # Patron email in exports and downloads. On-screen email is not gated.
    can :view_email, Address if user.is_resident?
  end

  # What box office staff and administrators may do to any order or patron.
  def staff_order_and_patron_rules
    can :read, [TicketOrder, DonationOrder]
    can %i[update update_notes set_wheelchair cancel_held_during_seating resend_confirmation], TicketOrder
    can :update_notes, Order
    # The patron form's New and Create. A theater user's patrons are made by
    # placing an order.
    can %i[make read update], Address
    can %i[view_email view_donor_info], Address
  end
end
