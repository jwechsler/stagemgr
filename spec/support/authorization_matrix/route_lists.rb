# Explicit lists the request matrix guards compare the router and the admin
# controllers against. A change to routes or controllers that alters one of
# these lists has to be made here too, in the same change.
module AuthorizationMatrix
  # Routes whose controller has neither the action nor a template for it.
  # A request to one raises instead of answering.
  ROUTED_WITHOUT_ACTION = {
    'admin/auto_complete' => %w[
      address create destroy edit new show update
    ],
    'admin/donation_orders' => %w[
      destroy
    ],
    'admin/flex_pass_orders' => %w[
      destroy new
    ],
    'admin/imports' => %w[
      destroy edit new show update
    ],
    'admin/membership_offer_orders' => %w[
      destroy edit show update
    ],
    'admin/membership_orders' => %w[
      destroy
    ],
    'admin/orders' => %w[
      cash_payment_form create credit_card_payment_form destroy new update
    ],
    'admin/payment_types' => %w[
      create show
    ],
    'admin/performance' => %w[
      destroy
    ],
    'admin/service_item_templates' => %w[
      destroy
    ],
    'admin/special_offers' => %w[
      destroy
    ],
    'admin/ticket_classes' => %w[
      show
    ],
    'admin/ticket_orders' => %w[
      cash_payment_form credit_card_payment_form destroy
    ]
  }.flat_map { |controller, actions| actions.map { |action| "#{controller}##{action}" } }.sort.freeze

  # Public controller methods no route reaches. Most are helpers the order
  # controllers share.
  DEFINED_WITHOUT_ROUTE = {
    'admin/addresses' => %w[
      get_autocomplete_items get_autocomplete_order get_prefix
    ],
    'admin/auto_complete' => %w[
      any_production_code
    ],
    'admin/donation_orders' => %w[
      common_params convert_button_label_to_state fulfill_without_printing lgl_replicate pass_donation_charge_text
      patron_facing_error? payment_text_for payment_types process_order rescue_error
      set_payment_accessors_from_params special_feature_footnotes_for unclaim_selected unclaimed update_notes
      update_order_notes_from_params validate_web_order
    ],
    'admin/exchange_ticket_orders' => %w[
      common_params convert_button_label_to_state create_ticket_order_for_performance in_person_sales_place
      order_production order_production= order_production_id order_production_id= pass_donation_charge_text
      patron_facing_error? payment_text_for payment_types preset_line_items_for_display process_order rescue_error
      set_exchange_service_fees_for_order set_payment_accessors_from_params special_feature_footnotes_for
      ticket_order_common_params ticket_pickup_place update_order_notes_from_params validate_web_order
    ],
    'admin/flex_pass_orders' => %w[
      cancel common_flex_pass_order_params common_params convert_button_label_to_state fulfill fulfill_selected
      fulfill_without_printing lgl_replicate pass_donation_charge_text patron_facing_error? payment_text_for
      payment_types process_order rescue_error set_payment_accessors_from_params special_feature_footnotes_for
      unclaim_selected unclaimed update_notes update_order_notes_from_params validate_web_order
    ],
    'admin/membership_orders' => %w[
      build_membership_order common_membership_order_params common_params convert_button_label_to_state fulfill
      pass_donation_charge_text patron_facing_error? payment_text_for payment_types process_order raw rescue_error
      safe_join set_payment_accessors_from_params special_feature_footnotes_for to_sentence
      update_order_notes_from_params validate_web_order
    ],
    'admin/orders' => %w[
      common_params convert_button_label_to_state pass_donation_charge_text patron_facing_error? payment_text_for
      payment_types process_order rescue_error set_payment_accessors_from_params special_feature_footnotes_for
      update_order_notes_from_params validate_web_order
    ],
    'admin/reports' => %w[
      select_week_of ticket_print_failure_messages ticket_print_failure_time ticket_printer_option_label
      ticket_printer_options ticket_printer_options_can_print? ticket_printer_status_messages
      ticket_printing_handles
    ],
    'admin/theaters' => %w[
      remove_empty_logo
    ],
    'admin/ticket_orders' => %w[
      autocomplete_ticket_class_ticket_class_code common_params convert_button_label_to_state
      create_ticket_order_for_performance fulfill_without_printing get_autocomplete_items get_autocomplete_order
      get_prefix in_person_sales_place lgl_replicate order_production order_production= order_production_id
      order_production_id= order_production_status pass_donation_charge_text patron_facing_error? payment_text_for
      payment_types preset_line_items_for_display process_order rescue_error
      sellable_performances_with_partial_code set_exchange_service_fees_for_order set_payment_accessors_from_params
      set_ticket_classes_for_line_items show_fulfillment_line? special_feature_footnotes_for
      ticket_order_common_params ticket_order_fulfillment_line ticket_order_recent_scans ticket_pickup_place
      unclaim_selected update_order_notes_from_params validate_web_order
    ]
  }.flat_map { |controller, actions| actions.map { |action| "#{controller}##{action}" } }.sort.freeze

  # Controllers allowed to declare skip_authorization_check, as
  # "file: declaration" lines.
  SKIP_AUTHORIZATION_CHECK = [].freeze

  # Controllers that switch off cancancan's resource loading or
  # authorization and authorize by hand instead.
  SKIP_RESOURCE_AUTHORIZATION = [
    'imports_controller.rb: skip_authorize_resource',
    'orders_controller.rb: skip_authorize_resource only: :lgl_replicate',
    'productions_controller.rb: skip_load_and_authorize_resource only: %i[allocation_sync_status search resolve_group]'
  ].freeze
end
