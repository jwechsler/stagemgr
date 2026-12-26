# This file is auto-generated from the current state of the database. Instead
# of editing this file, please use the migrations feature of Active Record to
# incrementally modify your database, and then regenerate this schema definition.
#
# This file is the source Rails uses to define your schema when running `bin/rails
# db:schema:load`. When creating a new database, `bin/rails db:schema:load` tends to
# be faster and is potentially less error prone than running all of your
# migrations from scratch. Old migrations may fail to apply correctly if those
# migrations use external dependencies or application code.
#
# It's strongly recommended that you check this file into your version control system.

ActiveRecord::Schema[7.2].define(version: 2026_12_24_130000) do
  create_table "active_storage_attachments", charset: "utf8mb4", collation: "utf8mb4_0900_ai_ci", force: :cascade do |t|
    t.string "name", null: false
    t.string "record_type", null: false
    t.bigint "record_id", null: false
    t.bigint "blob_id", null: false
    t.datetime "created_at", precision: nil, null: false
    t.index ["blob_id"], name: "index_active_storage_attachments_on_blob_id"
    t.index ["record_type", "record_id", "name", "blob_id"], name: "index_active_storage_attachments_uniqueness", unique: true
  end

  create_table "active_storage_blobs", charset: "utf8mb4", collation: "utf8mb4_0900_ai_ci", force: :cascade do |t|
    t.string "key", null: false
    t.string "filename", null: false
    t.string "content_type"
    t.text "metadata", size: :medium
    t.bigint "byte_size", null: false
    t.string "checksum"
    t.datetime "created_at", precision: nil, null: false
    t.string "service_name", null: false
    t.index ["key"], name: "index_active_storage_blobs_on_key", unique: true
  end

  create_table "active_storage_variant_records", charset: "utf8mb4", collation: "utf8mb4_0900_ai_ci", force: :cascade do |t|
    t.bigint "blob_id", null: false
    t.string "variation_digest", null: false
    t.index ["blob_id", "variation_digest"], name: "index_active_storage_variant_records_uniqueness", unique: true
  end

  create_table "address_tags", id: :integer, charset: "utf8mb4", collation: "utf8mb4_0900_ai_ci", force: :cascade do |t|
    t.integer "address_id"
    t.integer "theater_id"
    t.string "tag_label"
    t.string "tag_value"
    t.datetime "created_at", precision: nil
    t.datetime "updated_at", precision: nil
    t.index ["address_id"], name: "address_tags_to_address"
    t.index ["theater_id", "address_id"], name: "index_address_tags_on_theater_id_and_address_id"
    t.index ["theater_id"], name: "address_tags_to_theater"
  end

  create_table "addresses", id: :integer, charset: "utf8mb4", collation: "utf8mb4_0900_ai_ci", force: :cascade do |t|
    t.string "first_name"
    t.string "last_name"
    t.string "email"
    t.string "line1"
    t.string "line2"
    t.string "city"
    t.string "state"
    t.string "zipcode"
    t.boolean "on_mailing_list"
    t.datetime "created_at", precision: nil
    t.datetime "updated_at", precision: nil
    t.string "phone"
    t.integer "add_to_mail_list"
    t.string "street_number"
    t.string "street"
    t.string "street_type"
    t.string "unit"
    t.string "unit_prefix"
    t.string "search_name"
    t.datetime "sf_last_sync_at", precision: nil
    t.string "full_name"
    t.string "middle_name"
    t.string "prefix"
    t.integer "sf_purge"
    t.string "sf_contact_id"
    t.boolean "placeholder", default: false
    t.boolean "vip"
    t.string "last_first_name"
    t.string "processor_id"
    t.string "donor_tier_for_last_fiscal_year"
    t.string "donor_tier_for_current_fiscal_year"
    t.index ["email"], name: "index_addresses_on_email"
    t.index ["first_name"], name: "index_addresses_on_first_name"
    t.index ["last_first_name"], name: "index_addresses_on_last_first_name"
    t.index ["last_name", "first_name"], name: "index_addresses_on_last_name_and_first_name"
    t.index ["search_name", "email"], name: "index_addresses_on_search_name_and_email"
    t.index ["street_number", "street", "city", "search_name"], name: "index_address_search", length: { street_number: 20, street: 100, city: 60, search_name: 100 }
    t.index ["updated_at"], name: "index_addresses_on_updated_at"
  end

  create_table "addresses_productions", primary_key: ["address_id", "production_id"], charset: "utf8mb4", collation: "utf8mb4_0900_ai_ci", force: :cascade do |t|
    t.integer "address_id", null: false
    t.integer "production_id", null: false
    t.index ["production_id"], name: "index_addresses_productions_on_production_id"
  end

  create_table "audits", id: :integer, charset: "utf8mb4", collation: "utf8mb4_0900_ai_ci", force: :cascade do |t|
    t.integer "auditable_id"
    t.string "auditable_type"
    t.integer "associated_id"
    t.string "associated_type"
    t.integer "user_id"
    t.string "user_type"
    t.string "username"
    t.string "action"
    t.text "audited_changes", size: :medium
    t.integer "version", default: 0
    t.string "comment"
    t.string "remote_address"
    t.datetime "created_at", precision: nil
    t.string "request_uuid"
    t.index ["associated_type", "associated_id"], name: "associated_index"
    t.index ["auditable_type", "auditable_id"], name: "auditable_index"
    t.index ["created_at"], name: "index_audits_on_created_at"
    t.index ["request_uuid"], name: "index_audits_on_request_uuid"
    t.index ["user_id", "user_type"], name: "user_index"
  end

  create_table "default_ticket_classes", id: :integer, charset: "utf8mb4", collation: "utf8mb4_0900_ai_ci", force: :cascade do |t|
    t.string "class_code"
    t.string "class_name"
    t.string "description"
    t.integer "minutes_before_show"
    t.decimal "ticket_price", precision: 6, scale: 2
    t.string "ticket_type"
    t.decimal "ticketing_fee", precision: 6, scale: 2
    t.boolean "web_visible"
    t.datetime "created_at", precision: nil
    t.datetime "updated_at", precision: nil
    t.boolean "auto_attach"
    t.boolean "software_managed"
    t.boolean "holds_seats", default: true
    t.string "purchase_page_annotation"
    t.text "purchase_email_annotation", size: :medium
    t.boolean "assigns_seats", default: false
    t.boolean "show_in_pricing_range", default: true
    t.boolean "suppress_receipt"
    t.boolean "hide_pricing"
    t.boolean "complimentary", default: false
    t.boolean "exchangeable", default: false
    t.decimal "royalty_amount", precision: 8, scale: 2
    t.string "zone_id", limit: 2, default: "*", null: false
    t.string "admission", limit: 16, default: "in_person", null: false
  end

  create_table "festivals", charset: "utf8mb4", collation: "utf8mb4_0900_ai_ci", force: :cascade do |t|
    t.string "name", null: false
    t.string "url_name"
    t.text "description"
    t.string "short_description"
    t.string "status", default: "Active", null: false
    t.boolean "landing_page_enabled", default: false, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["status"], name: "index_festivals_on_status"
    t.index ["url_name"], name: "index_festivals_on_url_name", unique: true
  end

  create_table "file_stores", id: :integer, charset: "utf8mb4", collation: "utf8mb4_0900_ai_ci", force: :cascade do |t|
    t.integer "user_id"
    t.text "notes", size: :medium
    t.string "worker"
    t.datetime "created_at", precision: nil
    t.datetime "updated_at", precision: nil
    t.string "format"
    t.index ["user_id"], name: "index_file_stores_on_user_id"
  end

  create_table "flex_pass_offer_tags", charset: "utf8mb4", collation: "utf8mb4_0900_ai_ci", force: :cascade do |t|
    t.integer "flex_pass_offer_id", null: false
    t.string "name", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["flex_pass_offer_id", "name"], name: "index_flex_pass_offer_tags_on_flex_pass_offer_id_and_name", unique: true
    t.index ["name"], name: "index_flex_pass_offer_tags_on_name"
  end

  create_table "flex_pass_offers", id: :integer, charset: "utf8mb4", collation: "utf8mb4_0900_ai_ci", force: :cascade do |t|
    t.integer "theater_id"
    t.decimal "price", precision: 8, scale: 2, null: false
    t.integer "number_of_tickets"
    t.datetime "created_at", precision: nil
    t.datetime "updated_at", precision: nil
    t.string "name"
    t.boolean "active", default: true, null: false
    t.boolean "exclude_theater", default: false, null: false
    t.boolean "redeem_immediately"
    t.text "description", size: :medium
    t.string "short_description"
    t.decimal "facility_fee", precision: 8, scale: 2
    t.decimal "spiff", precision: 8, scale: 2
    t.decimal "flat_payout", precision: 8, scale: 2
    t.string "use_ticket_class_code"
    t.integer "months_till_expiration", default: 12
    t.boolean "on_sale_to_public", default: false
    t.string "code_prefix"
    t.integer "maximum_uses_per_production"
    t.bigint "festival_id"
    t.integer "maximum_uses_per_performance"
    t.text "autofulfill_performance_codes", size: :medium
    t.index ["festival_id"], name: "index_flex_pass_offers_on_festival_id"
  end

  create_table "flex_passes", id: :integer, charset: "utf8mb4", collation: "utf8mb4_0900_ai_ci", force: :cascade do |t|
    t.string "code"
    t.integer "address_id"
    t.integer "flex_pass_offer_id"
    t.datetime "created_at", precision: nil
    t.datetime "updated_at", precision: nil
    t.integer "flex_pass_line_item_id"
    t.date "expiration_date"
    t.boolean "active", default: true
    t.index ["flex_pass_offer_id"], name: "index_flex_passes_on_flex_pass_offer_id"
  end

  create_table "house_counts", charset: "utf8mb4", collation: "utf8mb4_0900_ai_ci", force: :cascade do |t|
    t.integer "performance_id", null: false
    t.integer "total_seats", default: 0, null: false
    t.integer "sold_seats", default: 0, null: false
    t.integer "available_seats", default: 0, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.integer "held_seats", default: 0, null: false
    t.decimal "max_ticket_price", precision: 8, scale: 2
    t.boolean "sold_out", default: false, null: false
    t.boolean "near_capacity", default: false, null: false
    t.decimal "min_ticket_price", precision: 8, scale: 2
    t.integer "projected_seats"
    t.decimal "pace_share", precision: 5, scale: 4
    t.integer "pace_sold"
    t.string "pace_source", limit: 8
    t.date "pace_as_of"
    t.integer "comp_seats", default: 0
    t.index ["performance_id"], name: "index_house_counts_on_performance_id"
  end

  create_table "job_metadata", charset: "utf8mb4", collation: "utf8mb4_0900_ai_ci", force: :cascade do |t|
    t.string "job_name"
    t.datetime "last_run_at", precision: nil
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["job_name"], name: "index_job_metadata_on_job_name", unique: true
  end

  create_table "lgl_settings", charset: "utf8mb4", collation: "utf8mb4_0900_ai_ci", force: :cascade do |t|
    t.string "key", null: false
    t.string "value"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["key"], name: "index_lgl_settings_on_key", unique: true
  end

  create_table "line_items", id: :integer, charset: "utf8mb4", collation: "utf8mb4_0900_ai_ci", force: :cascade do |t|
    t.integer "ticket_class_id"
    t.integer "order_id", null: false
    t.integer "ticket_count"
    t.datetime "created_at", precision: nil
    t.datetime "updated_at", precision: nil
    t.string "type"
    t.integer "special_offer_id"
    t.integer "flex_pass_offer_id"
    t.integer "membership_id"
    t.integer "membership_offer_id"
    t.integer "address_id"
    t.float "facility_fee"
    t.string "description"
    t.string "internal_description"
    t.boolean "generated_from_split"
    t.decimal "price_override", precision: 8, scale: 2
    t.decimal "amount", precision: 8, scale: 2, default: "0.0"
    t.boolean "suppress_for_pass_payments", default: false
    t.integer "seat_assignment_id"
    t.index ["address_id"], name: "index_line_items_on_address_id"
    t.index ["membership_id"], name: "index_line_items_on_membership_id"
    t.index ["order_id"], name: "line_items_oid_i"
    t.index ["seat_assignment_id"], name: "index_line_items_on_seat_assignment_id", unique: true
    t.index ["ticket_class_id"], name: "line_items_to_ticket_class"
  end

  create_table "locations", charset: "utf8mb4", collation: "utf8mb4_0900_ai_ci", force: :cascade do |t|
    t.string "name", null: false
    t.string "street_address"
    t.string "city_state_zip"
    t.string "pickup_point", default: "box office", null: false
    t.string "pickup_window_text"
    t.integer "doors_open_minutes_before"
    t.boolean "home", default: false, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["name"], name: "index_locations_on_name", unique: true
  end

  create_table "membership_offer_tags", charset: "utf8mb4", collation: "utf8mb4_0900_ai_ci", force: :cascade do |t|
    t.integer "membership_offer_id", null: false
    t.string "name", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["membership_offer_id", "name"], name: "index_membership_offer_tags_on_membership_offer_id_and_name", unique: true
    t.index ["name"], name: "index_membership_offer_tags_on_name"
  end

  create_table "membership_offers", id: :integer, charset: "utf8mb4", collation: "utf8mb4_0900_ai_ci", force: :cascade do |t|
    t.string "name"
    t.text "email_html", size: :medium
    t.string "use_ticket_class_code"
    t.datetime "created_at", precision: nil
    t.datetime "updated_at", precision: nil
    t.integer "tickets_per_performance"
    t.text "html_description", size: :medium
    t.string "myemma_group"
    t.string "use_member_friend_code"
    t.boolean "on_sale", default: true
    t.integer "trial_period", default: 0
    t.boolean "restricted_to_first_time", default: false
    t.integer "max_cycles_if_gift"
    t.string "status", default: "Active"
    t.string "price_id"
    t.integer "max_festival_tickets_in_advance"
    t.string "membership_type", default: "production", null: false
    t.string "billing_interval"
    t.integer "billing_interval_count"
    t.datetime "billing_period_synced_at", precision: nil
  end

  create_table "memberships", id: :integer, charset: "utf8mb4", collation: "utf8mb4_0900_ai_ci", force: :cascade do |t|
    t.integer "membership_offer_id"
    t.date "member_since"
    t.integer "address_id"
    t.string "member_code"
    t.string "status"
    t.datetime "created_at", precision: nil
    t.datetime "updated_at", precision: nil
    t.string "profile_id"
    t.integer "cycles_active"
    t.decimal "aggregate_amount", precision: 10, scale: 2
    t.date "next_billing_date"
    t.string "preferred_seating", default: "Best available (center)"
    t.date "final_payment_due_date"
    t.integer "total_billing_cycles"
    t.float "recurring_amount"
    t.date "start_date"
    t.date "ended_at"
    t.boolean "cancel_at_period_end", default: false
    t.date "expires_on"
  end

  create_table "order_task_suppressions", id: :integer, charset: "utf8mb4", collation: "utf8mb4_0900_ai_ci", force: :cascade do |t|
    t.string "task_type"
    t.string "method_name"
    t.integer "payment_type_id"
    t.datetime "created_at", precision: nil, null: false
    t.datetime "updated_at", precision: nil, null: false
  end

  create_table "order_tasks", id: :integer, charset: "utf8mb4", collation: "utf8mb4_0900_ai_ci", force: :cascade do |t|
    t.datetime "execute_at", precision: nil
    t.integer "order_id"
    t.string "type"
    t.string "status"
    t.integer "attempts"
    t.string "method_symbol"
    t.text "result", size: :medium
    t.datetime "created_at", precision: nil
    t.datetime "updated_at", precision: nil
    t.integer "repeat_monthly_interval"
    t.string "notifications"
    t.index ["order_id"], name: "fk_order_tasks"
    t.index ["status", "execute_at"], name: "index_order_tasks_on_status_and_execute_at"
  end

  create_table "orders", id: :integer, charset: "utf8mb4", collation: "utf8mb4_0900_ai_ci", force: :cascade do |t|
    t.integer "performance_id"
    t.string "status"
    t.datetime "created_at", precision: nil
    t.datetime "updated_at", precision: nil
    t.text "notes", size: :medium
    t.integer "address_id", null: false
    t.string "special_offer_code"
    t.string "ip_address"
    t.integer "theater_id"
    t.string "type", default: "Order"
    t.string "marketing_source"
    t.integer "print_order_id"
    t.datetime "sf_last_sync_at", precision: nil
    t.string "special_request"
    t.string "sf_order_id"
    t.boolean "gift", default: false
    t.string "recipient_name"
    t.string "recipient_email"
    t.date "gift_date"
    t.integer "recipient_address_id"
    t.string "campaign", default: "Online"
    t.integer "payment_type_id"
    t.string "hold_under"
    t.integer "exchange_source_id"
    t.string "uuid", null: false
    t.integer "split_source_id"
    t.boolean "suppress_receipt", default: false
    t.string "flex_pass_code"
    t.string "review_reason"
    t.datetime "review_flagged_at", precision: nil
    t.datetime "reviewed_at", precision: nil
    t.integer "reviewed_by_id"
    t.text "review_note"
    t.integer "production_id"
    t.bigint "lgl_gift_id"
    t.boolean "digital_ticket", default: false, null: false
    t.string "ticket_token"
    t.string "fulfilled_via"
    t.datetime "fulfilled_at"
    t.string "print_service"
    t.index ["address_id"], name: "address_owns_orders"
    t.index ["created_at"], name: "index_orders_on_created_at"
    t.index ["exchange_source_id"], name: "index_orders_on_exchange_source_id"
    t.index ["flex_pass_code"], name: "index_orders_on_flex_pass_code"
    t.index ["id"], name: "orders_id_i"
    t.index ["lgl_gift_id"], name: "index_orders_on_lgl_gift_id"
    t.index ["performance_id"], name: "index_orders_on_performance_id"
    t.index ["production_id"], name: "index_orders_on_production_id"
    t.index ["recipient_address_id"], name: "recipient_address_id_idx"
    t.index ["review_flagged_at"], name: "index_orders_on_review_flagged_at"
    t.index ["split_source_id"], name: "index_orders_on_split_source_id"
    t.index ["status"], name: "index_orders_on_status"
    t.index ["theater_id", "address_id"], name: "index_orders_on_theater_id_and_address_id"
    t.index ["ticket_token"], name: "index_orders_on_ticket_token", unique: true
    t.index ["type", "status"], name: "index_orders_on_type_and_status"
    t.index ["updated_at", "performance_id"], name: "index_orders_on_updated_at_and_performance_id"
    t.index ["uuid"], name: "index_orders_on_uuid", unique: true
  end

  create_table "payment_restrictions", id: :integer, charset: "utf8mb4", collation: "utf8mb4_0900_ai_ci", force: :cascade do |t|
    t.integer "performance_id"
    t.integer "payment_type_id"
    t.datetime "created_at", precision: nil
    t.datetime "updated_at", precision: nil
  end

  create_table "payment_types", id: :integer, charset: "utf8mb4", collation: "utf8mb4_0900_ai_ci", force: :cascade do |t|
    t.string "display_name"
    t.datetime "created_at", precision: nil
    t.datetime "updated_at", precision: nil
    t.string "type"
    t.boolean "allow_for_public", default: false
    t.boolean "allow_for_box_office", default: true
    t.string "restrict_to_ticket_classes"
    t.boolean "report_as_sales_collected", default: true
    t.boolean "allow_theater_user_holds", default: false
    t.boolean "report_as_production_revenue", default: true
  end

  create_table "payments", id: :integer, charset: "utf8mb4", collation: "utf8mb4_0900_ai_ci", force: :cascade do |t|
    t.integer "card_last_four"
    t.string "card_type"
    t.integer "card_expiration_year"
    t.integer "card_expiration_month"
    t.string "confirmation_code"
    t.integer "order_id"
    t.integer "payment_id"
    t.string "type"
    t.datetime "created_at", precision: nil
    t.datetime "updated_at", precision: nil
    t.integer "address_id"
    t.string "note"
    t.integer "flex_pass_id"
    t.integer "number_of_tickets"
    t.string "ip_address"
    t.string "transaction_id"
    t.integer "membership_id"
    t.datetime "processed_on", precision: nil
    t.string "ipn_track_id"
    t.integer "payment_type_id"
    t.integer "source_payment_type_id"
    t.decimal "processing_fee", precision: 8, scale: 2
    t.decimal "amount", precision: 8, scale: 2, default: "0.0"
    t.string "stripe_refund_id"
    t.index ["address_id"], name: "index_payments_on_address_id"
    t.index ["flex_pass_id"], name: "index_payments_on_flex_pass_id"
    t.index ["ipn_track_id"], name: "index_payments_on_ipn_track_id"
    t.index ["membership_id"], name: "index_payments_on_membership_id"
    t.index ["order_id"], name: "index_payments_on_order_id"
    t.index ["processed_on"], name: "index_payments_on_processed_on"
    t.index ["stripe_refund_id"], name: "index_payments_on_stripe_refund_id", unique: true
    t.index ["transaction_id"], name: "index_payments_on_transaction_id"
  end

  create_table "performance_broadcasts", charset: "utf8mb4", collation: "utf8mb4_0900_ai_ci", force: :cascade do |t|
    t.integer "performance_id", null: false
    t.integer "user_id", null: false
    t.string "subject", null: false
    t.string "from_address", null: false
    t.text "body", null: false
    t.integer "recipient_count"
    t.datetime "sent_at", precision: nil
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["performance_id"], name: "index_performance_broadcasts_on_performance_id"
    t.index ["sent_at"], name: "index_performance_broadcasts_on_sent_at"
    t.index ["user_id"], name: "index_performance_broadcasts_on_user_id"
  end

  create_table "performances", id: :integer, charset: "utf8mb4", collation: "utf8mb4_0900_ai_ci", force: :cascade do |t|
    t.integer "production_id"
    t.date "performance_date"
    t.time "performance_time"
    t.string "status"
    t.string "performance_code"
    t.datetime "created_at", precision: nil
    t.datetime "updated_at", precision: nil
    t.boolean "suppress_notification", default: false
    t.text "special_feature_display_markdown", size: :medium
    t.text "special_feature_email_markdown", size: :medium
    t.string "order_url_override"
    t.boolean "withhold_from_public", default: false
    t.datetime "activated_at", precision: nil
    t.index ["performance_date"], name: "index_performances_on_performance_date"
    t.index ["production_id"], name: "index_performances_on_production_id"
  end

  create_table "performances_special_features", primary_key: ["performance_id", "special_feature_id"], charset: "utf8mb4", collation: "utf8mb4_0900_ai_ci", force: :cascade do |t|
    t.integer "performance_id", null: false
    t.integer "special_feature_id", null: false
  end

  create_table "performances_ticket_classes", id: :integer, charset: "utf8mb4", collation: "utf8mb4_0900_ai_ci", force: :cascade do |t|
    t.integer "performance_id"
    t.integer "ticket_class_id"
  end

  create_table "pledges", id: :integer, charset: "utf8mb4", collation: "utf8mb4_0900_ai_ci", force: :cascade do |t|
    t.integer "order_id"
    t.string "profile_id"
    t.integer "address_id"
    t.integer "cycles_active"
    t.decimal "aggregate_amount", precision: 10, scale: 2
    t.date "next_billing_date"
    t.integer "failed_payment_count"
    t.integer "number_cycles_completed"
    t.decimal "outstanding_balance", precision: 10, scale: 2
    t.string "status"
    t.date "final_payment_due_date"
    t.datetime "created_at", precision: nil
    t.datetime "updated_at", precision: nil
    t.integer "number_cycles_remaining"
    t.integer "total_billing_cycles"
    t.float "recurring_amount"
    t.index ["address_id"], name: "index_pledges_on_address_id"
    t.index ["order_id"], name: "index_pledges_on_order_id"
    t.index ["profile_id"], name: "index_pledges_on_profile_id"
  end

  create_table "productions", id: :integer, charset: "utf8mb4", collation: "utf8mb4_0900_ai_ci", force: :cascade do |t|
    t.string "name"
    t.text "credit_lines", size: :medium
    t.date "first_preview_at"
    t.date "press_opening_at"
    t.date "opening_at"
    t.date "closing_at"
    t.text "show_description", size: :medium
    t.string "production_code"
    t.integer "capacity"
    t.string "additional_information_link"
    t.string "status", default: "---\n:from: \n:to: Inactive\n"
    t.integer "theater_id"
    t.datetime "created_at", precision: nil
    t.datetime "updated_at", precision: nil
    t.string "logo_url"
    t.string "myemma_attendee_group"
    t.integer "running_time"
    t.boolean "intermission", default: true
    t.text "follow_up_message", size: :medium
    t.text "follow_up_text", size: :medium
    t.text "confirmation_message", size: :medium
    t.text "follow_up_message_2", size: :medium
    t.string "production_class", default: "Play"
    t.integer "venue_id"
    t.string "short_description"
    t.integer "season"
    t.boolean "allow_late_seating", default: false
    t.datetime "sf_last_sync_at", precision: nil
    t.text "conversion_pixel_code", size: :medium
    t.text "calendar_callout", size: :medium
    t.string "survey_link"
    t.string "mailing_list_link"
    t.string "custom_label"
    t.integer "seat_map_id"
    t.string "override_service_items"
    t.string "override_first_exchange_items"
    t.string "override_addl_exchange_items"
    t.string "custom1"
    t.string "custom2"
    t.decimal "royalty_percent", precision: 5, scale: 2
    t.integer "allocation_sync_pending_count", default: 0, null: false
    t.bigint "festival_id"
    t.boolean "sales_recorded_externally", default: false, null: false
    t.bigint "lgl_event_id"
    t.index ["festival_id"], name: "index_productions_on_festival_id"
    t.index ["production_code"], name: "index_productions_on_production_code"
    t.index ["seat_map_id"], name: "index_productions_on_seat_map_id"
    t.index ["venue_id"], name: "index_productions_on_venue_id"
  end

  create_table "rate_of_sales", charset: "utf8mb4", collation: "utf8mb4_0900_ai_ci", force: :cascade do |t|
    t.date "day_of_sale"
    t.integer "production_id", null: false
    t.integer "total_single_tickets"
    t.integer "total_complimentary_tickets"
    t.decimal "gross_sales", precision: 8, scale: 2
    t.decimal "processing_fees", precision: 8, scale: 2
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.integer "order_count", default: 0, null: false
    t.decimal "ticketing_fees", precision: 8, scale: 2
    t.index ["day_of_sale", "production_id"], name: "index_rate_of_sales_on_day_of_sale_and_production_id", unique: true
    t.index ["production_id"], name: "fk_rails_e797c43455"
  end

  create_table "resourced_ticket_classes", charset: "utf8mb4", collation: "utf8mb4_0900_ai_ci", force: :cascade do |t|
    t.string "class_code", null: false
    t.string "class_name"
    t.string "description"
    t.string "ticket_type"
    t.integer "minutes_before_show"
    t.boolean "web_visible"
    t.boolean "software_managed"
    t.boolean "holds_seats", default: false
    t.boolean "assigns_seats", default: false
    t.boolean "show_in_pricing_range", default: true
    t.boolean "suppress_receipt", default: false
    t.boolean "hide_pricing"
    t.boolean "complimentary", default: false
    t.boolean "exchangeable", default: false
    t.decimal "ticketing_fee", precision: 8, scale: 2, default: "0.0"
    t.decimal "ticket_price", precision: 8, scale: 2, default: "0.0"
    t.decimal "royalty_amount", precision: 8, scale: 2
    t.string "zone_id", limit: 2, default: "*", null: false
    t.integer "quantity", null: false
    t.integer "changeover_minutes", default: 0, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "purchase_page_annotation"
    t.text "purchase_email_annotation", size: :medium
    t.integer "sync_pending_count", default: 0, null: false
    t.string "admission", limit: 16, default: "in_person", null: false
    t.index ["class_code"], name: "index_resourced_ticket_classes_on_class_code", unique: true
  end

  create_table "resourced_ticket_classes_venues", primary_key: ["resourced_ticket_class_id", "venue_id"], charset: "utf8mb4", collation: "utf8mb4_0900_ai_ci", force: :cascade do |t|
    t.bigint "resourced_ticket_class_id", null: false
    t.bigint "venue_id", null: false
  end

  create_table "scanner_devices", charset: "utf8mb4", collation: "utf8mb4_0900_ai_ci", force: :cascade do |t|
    t.string "name", null: false
    t.string "token_digest"
    t.string "pairing_code_digest"
    t.datetime "pairing_expires_at"
    t.datetime "last_seen_at"
    t.datetime "revoked_at"
    t.integer "created_by_id"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.integer "venue_id"
    t.index ["created_by_id"], name: "index_scanner_devices_on_created_by_id"
    t.index ["pairing_code_digest"], name: "index_scanner_devices_on_pairing_code_digest"
    t.index ["token_digest"], name: "index_scanner_devices_on_token_digest", unique: true
    t.index ["venue_id"], name: "index_scanner_devices_on_venue_id"
  end

  create_table "seat_assignments", id: :integer, charset: "utf8mb4", collation: "utf8mb4_0900_ai_ci", force: :cascade do |t|
    t.integer "order_id"
    t.integer "seat_id"
    t.integer "performance_id"
    t.string "status", default: "Available"
    t.datetime "created_at", precision: nil, null: false
    t.datetime "updated_at", precision: nil, null: false
    t.integer "ticket_class_id"
    t.string "order_uuid"
    t.string "accessibility"
    t.decimal "price_override", precision: 8, scale: 2
    t.index ["order_id"], name: "index_seat_assignments_on_order_id"
    t.index ["order_uuid"], name: "index_seat_assignments_on_order_uuid"
    t.index ["performance_id"], name: "index_seat_assignments_on_performance_id"
    t.index ["seat_id"], name: "index_seat_assignments_on_seat_id"
    t.index ["status", "updated_at"], name: "seat_assignments_on_updated_and_status"
  end

  create_table "seat_assignments_recovery", id: :integer, default: 0, charset: "utf8mb4", collation: "utf8mb4_0900_ai_ci", force: :cascade do |t|
    t.integer "order_id"
    t.integer "seat_id"
    t.integer "seat_map_id"
    t.integer "performance_id"
    t.string "status", default: "Available"
    t.datetime "created_at", precision: nil, null: false
    t.datetime "updated_at", precision: nil, null: false
  end

  create_table "seat_maps", id: :integer, charset: "utf8mb4", collation: "utf8mb4_0900_ai_ci", force: :cascade do |t|
    t.string "label"
    t.integer "venue_id"
    t.datetime "created_at", precision: nil, null: false
    t.datetime "updated_at", precision: nil, null: false
    t.boolean "present_as_zoned", default: false, null: false
    t.index ["venue_id"], name: "index_seat_maps_on_venue_id"
  end

  create_table "seats", id: :integer, charset: "utf8mb4", collation: "utf8mb4_0900_ai_ci", force: :cascade do |t|
    t.string "location", null: false
    t.string "zone", default: "A", null: false
    t.string "row", null: false
    t.integer "seat_number", null: false
    t.integer "seat_map_id"
    t.datetime "created_at", precision: nil, null: false
    t.datetime "updated_at", precision: nil, null: false
    t.integer "origin_x"
    t.integer "origin_y"
    t.integer "width"
    t.integer "height"
    t.string "feature"
    t.string "block_code"
    t.index ["seat_map_id"], name: "index_seats_on_seat_map_id"
  end

  create_table "service_item_templates", id: :integer, charset: "utf8mb4", collation: "utf8mb4_0900_ai_ci", force: :cascade do |t|
    t.string "name"
    t.string "description", null: false
    t.float "amount"
    t.float "facility_fee"
    t.datetime "created_at", precision: nil, null: false
    t.datetime "updated_at", precision: nil, null: false
    t.string "internal_description"
    t.boolean "user_selectable", default: true
    t.boolean "suppress_for_pass_payments", default: false
    t.index ["name"], name: "index_service_item_templates_on_name", unique: true
  end

  create_table "special_features", id: :integer, charset: "utf8mb4", collation: "utf8mb4_0900_ai_ci", force: :cascade do |t|
    t.string "short_name"
    t.text "description", size: :medium
    t.datetime "created_at", precision: nil
    t.datetime "updated_at", precision: nil
    t.string "status", default: "Active"
    t.text "email_description", size: :medium
  end

  create_table "special_offers", id: :integer, charset: "utf8mb4", collation: "utf8mb4_0900_ai_ci", force: :cascade do |t|
    t.integer "performance_id"
    t.integer "production_id"
    t.integer "theater_id"
    t.float "amount", default: 0.0
    t.string "type"
    t.string "code"
    t.datetime "created_at", precision: nil
    t.datetime "updated_at", precision: nil
    t.integer "number_of_uses"
    t.date "auto_expire"
    t.string "status", default: "Active"
    t.string "ticket_class_code"
    t.boolean "system_generated", default: false
    t.string "change_ticket_class_code"
    t.integer "max_tickets_per_order", default: 0
    t.integer "membership_id"
    t.datetime "auto_start", precision: nil
    t.date "performance_start_range"
    t.date "performance_end_range"
    t.integer "day_restrictions", default: 0
    t.integer "buy_quantity"
    t.integer "get_quantity"
    t.index ["code"], name: "index_special_offers_on_code"
    t.index ["performance_id"], name: "index_special_offers_on_performance_id"
    t.index ["production_id"], name: "index_special_offers_on_production_id"
    t.index ["system_generated"], name: "index_special_offers_on_system_generated"
    t.index ["theater_id"], name: "index_special_offers_on_theater_id"
  end

  create_table "theater_tags", charset: "utf8mb4", collation: "utf8mb4_0900_ai_ci", force: :cascade do |t|
    t.integer "theater_id", null: false
    t.string "name", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["name"], name: "index_theater_tags_on_name"
    t.index ["theater_id"], name: "index_theater_tags_on_theater_id"
  end

  create_table "theaters", id: :integer, charset: "utf8mb4", collation: "utf8mb4_0900_ai_ci", force: :cascade do |t|
    t.string "name"
    t.string "url"
    t.string "theater_class"
    t.string "status"
    t.datetime "created_at", precision: nil
    t.datetime "updated_at", precision: nil
    t.string "default_service_items"
    t.string "default_first_exchange_items"
    t.string "default_addl_exchange_items"
    t.string "myemma_attendee_group"
    t.boolean "accepts_donations", default: false
    t.text "donation_appeal"
    t.text "secondary_donation_appeal"
  end

  create_table "theaters_users", primary_key: ["theater_id", "user_id"], charset: "utf8mb4", collation: "utf8mb4_0900_ai_ci", force: :cascade do |t|
    t.integer "theater_id", null: false
    t.integer "user_id", null: false
  end

  create_table "ticket_class_allocations", id: :integer, charset: "utf8mb4", collation: "utf8mb4_0900_ai_ci", force: :cascade do |t|
    t.integer "performance_id"
    t.integer "ticket_class_id"
    t.boolean "available"
    t.integer "ticket_limit"
    t.datetime "created_at", precision: nil
    t.datetime "updated_at", precision: nil
    t.boolean "shiftable", default: false
    t.string "shift_to_code"
    t.integer "shift_days_before_performance"
    t.integer "shift_when_capacity_over"
    t.index ["performance_id", "ticket_class_id"], name: "index_tca_on_performance_and_ticket_class"
  end

  create_table "ticket_classes", id: :integer, charset: "utf8mb4", collation: "utf8mb4_0900_ai_ci", force: :cascade do |t|
    t.string "class_code"
    t.string "class_name"
    t.boolean "web_visible"
    t.string "ticket_type"
    t.integer "minutes_before_show"
    t.integer "production_id"
    t.string "description"
    t.datetime "created_at", precision: nil
    t.datetime "updated_at", precision: nil
    t.boolean "auto_attach"
    t.boolean "software_managed"
    t.boolean "holds_seats", default: true
    t.string "purchase_page_annotation"
    t.text "purchase_email_annotation", size: :medium
    t.boolean "assigns_seats", default: false
    t.boolean "show_in_pricing_range", default: true
    t.boolean "suppress_receipt", default: false
    t.boolean "hide_pricing"
    t.boolean "complimentary", default: false
    t.boolean "exchangeable", default: false
    t.decimal "ticketing_fee", precision: 8, scale: 2, default: "0.0"
    t.decimal "ticket_price", precision: 8, scale: 2, default: "0.0"
    t.decimal "royalty_amount", precision: 8, scale: 2
    t.string "zone_id", limit: 2, default: "*", null: false
    t.integer "resourced_ticket_class_id"
    t.string "admission", limit: 16, default: "in_person", null: false
    t.index ["resourced_ticket_class_id"], name: "index_ticket_classes_on_resourced_ticket_class_id"
  end

  create_table "ticket_scans", charset: "utf8mb4", collation: "utf8mb4_0900_ai_ci", force: :cascade do |t|
    t.integer "order_id"
    t.bigint "scanner_device_id", null: false
    t.string "result", null: false
    t.datetime "scanned_at", null: false
    t.boolean "offline", default: false, null: false
    t.string "client_scan_id"
    t.datetime "created_at", null: false
    t.index ["order_id"], name: "index_ticket_scans_on_order_id"
    t.index ["scanner_device_id", "client_scan_id"], name: "index_ticket_scans_on_scanner_device_id_and_client_scan_id", unique: true
    t.index ["scanner_device_id"], name: "index_ticket_scans_on_scanner_device_id"
  end

  create_table "users", id: :integer, charset: "utf8mb4", collation: "utf8mb4_0900_ai_ci", force: :cascade do |t|
    t.string "email", null: false
    t.string "crypted_password", null: false
    t.string "password_salt", null: false
    t.string "persistence_token", null: false
    t.string "single_access_token", null: false
    t.string "perishable_token", null: false
    t.boolean "is_administrator", null: false
    t.boolean "is_box_office_user", null: false
    t.integer "login_count", default: 0, null: false
    t.integer "failed_login_count", default: 0, null: false
    t.datetime "last_request_at", precision: nil
    t.datetime "current_login_at", precision: nil
    t.datetime "last_login_at", precision: nil
    t.string "current_login_ip"
    t.string "last_login_ip"
    t.datetime "created_at", precision: nil
    t.datetime "updated_at", precision: nil
    t.string "status", default: "Active"
    t.string "role"
    t.date "deactivates_on"
    t.index ["email"], name: "index_users_on_email"
    t.index ["perishable_token"], name: "index_users_on_perishable_token"
  end

  create_table "venues", id: :integer, charset: "utf8mb4", collation: "utf8mb4_0900_ai_ci", force: :cascade do |t|
    t.string "name"
    t.datetime "created_at", precision: nil
    t.datetime "updated_at", precision: nil
    t.string "ordinal_sort"
    t.bigint "location_id", null: false
    t.string "ticket_printer"
    t.index ["location_id"], name: "index_venues_on_location_id"
  end

  create_table "visit_blocks", charset: "utf8mb4", collation: "utf8mb4_0900_ai_ci", force: :cascade do |t|
    t.bigint "location_id", null: false
    t.string "title"
    t.string "kind", default: "text", null: false
    t.text "body"
    t.integer "position", default: 0, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["location_id"], name: "index_visit_blocks_on_location_id"
  end

  create_table "visit_blocks_venues", primary_key: ["visit_block_id", "venue_id"], charset: "utf8mb4", collation: "utf8mb4_0900_ai_ci", force: :cascade do |t|
    t.bigint "visit_block_id", null: false
    t.integer "venue_id", null: false
    t.index ["venue_id"], name: "index_visit_blocks_venues_on_venue_id"
  end

  add_foreign_key "active_storage_attachments", "active_storage_blobs", column: "blob_id"
  add_foreign_key "active_storage_variant_records", "active_storage_blobs", column: "blob_id"
  add_foreign_key "address_tags", "addresses", name: "address_tags_to_address", on_delete: :cascade
  add_foreign_key "address_tags", "theaters", name: "address_tags_to_theater", on_delete: :cascade
  add_foreign_key "flex_pass_offer_tags", "flex_pass_offers", on_delete: :cascade
  add_foreign_key "flex_pass_offers", "festivals", on_delete: :nullify
  add_foreign_key "house_counts", "performances"
  add_foreign_key "line_items", "orders", name: "line_items_to_orders", on_delete: :cascade
  add_foreign_key "line_items", "ticket_classes", name: "line_items_to_ticket_class"
  add_foreign_key "membership_offer_tags", "membership_offers", on_delete: :cascade
  add_foreign_key "order_tasks", "orders", name: "fk_order_tasks", on_delete: :cascade
  add_foreign_key "orders", "addresses", name: "orders_to_address"
  add_foreign_key "payments", "orders", name: "payments_to_orders", on_delete: :cascade
  add_foreign_key "performance_broadcasts", "performances"
  add_foreign_key "performance_broadcasts", "users"
  add_foreign_key "productions", "festivals", on_delete: :nullify
  add_foreign_key "rate_of_sales", "productions"
  add_foreign_key "scanner_devices", "users", column: "created_by_id", on_delete: :nullify
  add_foreign_key "theater_tags", "theaters", on_delete: :cascade
  add_foreign_key "ticket_scans", "orders", on_delete: :nullify
  add_foreign_key "ticket_scans", "scanner_devices"
  add_foreign_key "venues", "locations"
  add_foreign_key "visit_blocks", "locations"
  add_foreign_key "visit_blocks_venues", "venues"
  add_foreign_key "visit_blocks_venues", "visit_blocks"
end
