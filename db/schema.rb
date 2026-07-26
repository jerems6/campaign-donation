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

ActiveRecord::Schema[8.1].define(version: 2026_07_26_190006) do
  create_table "action_text_rich_texts", charset: "utf8mb4", collation: "utf8mb4_0900_ai_ci", force: :cascade do |t|
    t.text "body", size: :long
    t.datetime "created_at", null: false
    t.string "name", null: false
    t.bigint "record_id", null: false
    t.string "record_type", null: false
    t.datetime "updated_at", null: false
    t.index ["record_type", "record_id", "name"], name: "index_action_text_rich_texts_uniqueness", unique: true
  end

  create_table "active_storage_attachments", charset: "utf8mb4", collation: "utf8mb4_0900_ai_ci", force: :cascade do |t|
    t.bigint "blob_id", null: false
    t.datetime "created_at", null: false
    t.string "name", null: false
    t.bigint "record_id", null: false
    t.string "record_type", null: false
    t.index ["blob_id"], name: "index_active_storage_attachments_on_blob_id"
    t.index ["record_type", "record_id", "name", "blob_id"], name: "index_active_storage_attachments_uniqueness", unique: true
  end

  create_table "active_storage_blobs", charset: "utf8mb4", collation: "utf8mb4_0900_ai_ci", force: :cascade do |t|
    t.bigint "byte_size", null: false
    t.string "checksum"
    t.string "content_type"
    t.datetime "created_at", null: false
    t.string "filename", null: false
    t.string "key", null: false
    t.text "metadata"
    t.string "service_name", null: false
    t.index ["key"], name: "index_active_storage_blobs_on_key", unique: true
  end

  create_table "active_storage_variant_records", charset: "utf8mb4", collation: "utf8mb4_0900_ai_ci", force: :cascade do |t|
    t.bigint "blob_id", null: false
    t.string "variation_digest", null: false
    t.index ["blob_id", "variation_digest"], name: "index_active_storage_variant_records_uniqueness", unique: true
  end

  create_table "amount_tiers", charset: "utf8mb4", collation: "utf8mb4_0900_ai_ci", force: :cascade do |t|
    t.bigint "amount_ils_minor", null: false
    t.bigint "campaign_id", null: false
    t.datetime "created_at", null: false
    t.string "label_en", null: false
    t.string "label_he", null: false
    t.integer "position", null: false
    t.datetime "updated_at", null: false
    t.index ["campaign_id", "position"], name: "index_amount_tiers_on_campaign_id_and_position", unique: true
    t.index ["campaign_id"], name: "index_amount_tiers_on_campaign_id"
  end

  create_table "campaign_contents", charset: "utf8mb4", collation: "utf8mb4_0900_ai_ci", force: :cascade do |t|
    t.bigint "campaign_id", null: false
    t.datetime "created_at", null: false
    t.string "locale", null: false
    t.string "subtitle"
    t.string "title", null: false
    t.datetime "updated_at", null: false
    t.string "video_url"
    t.index ["campaign_id", "locale"], name: "index_campaign_contents_on_campaign_id_and_locale", unique: true
    t.index ["campaign_id"], name: "index_campaign_contents_on_campaign_id"
  end

  create_table "campaigns", charset: "utf8mb4", collation: "utf8mb4_0900_ai_ci", force: :cascade do |t|
    t.string "accent_color", null: false
    t.datetime "created_at", null: false
    t.bigint "goal_ils_minor", null: false
    t.string "slug", null: false
    t.datetime "updated_at", null: false
    t.index ["slug"], name: "index_campaigns_on_slug", unique: true
  end

  create_table "dedications", charset: "utf8mb4", collation: "utf8mb4_0900_ai_ci", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.bigint "dedicatable_id", null: false
    t.string "dedicatable_type", null: false
    t.string "dedicatee_name", null: false
    t.string "dedication_type", null: false
    t.text "personal_message"
    t.string "recipient_email", null: false
    t.string "recipient_name"
    t.datetime "updated_at", null: false
    t.index ["dedicatable_type", "dedicatable_id"], name: "index_dedications_on_dedicatable_type_and_dedicatable_id", unique: true
  end

  create_table "donations", charset: "utf8mb4", collation: "utf8mb4_0900_ai_ci", force: :cascade do |t|
    t.bigint "amount_ils_minor", null: false
    t.bigint "amount_minor", null: false
    t.bigint "campaign_id", null: false
    t.text "comment"
    t.datetime "created_at", null: false
    t.string "currency", null: false
    t.string "donor_email", null: false
    t.string "donor_first_name", null: false
    t.string "donor_last_name", null: false
    t.string "donor_phone", null: false
    t.boolean "donor_receipt_foreign_entity", default: false, null: false
    t.string "donor_receipt_id_number"
    t.string "donor_receipt_name"
    t.boolean "donor_receipt_name_differs", default: false, null: false
    t.decimal "fx_rate_to_ils", precision: 18, scale: 8, null: false
    t.integer "installment_number"
    t.string "privacy", default: "public_donation", null: false
    t.bigint "recurring_plan_id"
    t.date "scheduled_on", null: false
    t.string "status", default: "pending", null: false
    t.datetime "updated_at", null: false
    t.index ["campaign_id", "status", "created_at"], name: "index_donations_on_campaign_id_and_status_and_created_at"
    t.index ["campaign_id"], name: "index_donations_on_campaign_id"
    t.index ["recurring_plan_id", "installment_number"], name: "index_donations_on_recurring_plan_id_and_installment_number", unique: true
    t.index ["recurring_plan_id"], name: "index_donations_on_recurring_plan_id"
    t.index ["status", "scheduled_on"], name: "index_donations_on_status_and_scheduled_on"
  end

  create_table "exchange_rates", charset: "utf8mb4", collation: "utf8mb4_0900_ai_ci", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.string "currency", null: false
    t.datetime "fetched_at", null: false
    t.decimal "rate_to_ils", precision: 18, scale: 8, null: false
    t.datetime "updated_at", null: false
    t.index ["currency"], name: "index_exchange_rates_on_currency", unique: true
  end

  create_table "recurring_plans", charset: "utf8mb4", collation: "utf8mb4_0900_ai_ci", force: :cascade do |t|
    t.bigint "amount_minor", null: false
    t.bigint "campaign_id", null: false
    t.text "comment"
    t.datetime "created_at", null: false
    t.string "currency", null: false
    t.string "donor_email", null: false
    t.string "donor_first_name", null: false
    t.string "donor_last_name", null: false
    t.string "donor_phone", null: false
    t.boolean "donor_receipt_foreign_entity", default: false, null: false
    t.string "donor_receipt_id_number"
    t.string "donor_receipt_name"
    t.boolean "donor_receipt_name_differs", default: false, null: false
    t.integer "months", null: false
    t.string "privacy", default: "public_donation", null: false
    t.datetime "updated_at", null: false
    t.index ["campaign_id"], name: "index_recurring_plans_on_campaign_id"
  end

  add_foreign_key "active_storage_attachments", "active_storage_blobs", column: "blob_id"
  add_foreign_key "active_storage_variant_records", "active_storage_blobs", column: "blob_id"
  add_foreign_key "amount_tiers", "campaigns"
  add_foreign_key "campaign_contents", "campaigns"
  add_foreign_key "donations", "campaigns"
  add_foreign_key "donations", "recurring_plans"
  add_foreign_key "recurring_plans", "campaigns"
end
