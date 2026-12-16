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

ActiveRecord::Schema[8.1].define(version: 2026_12_16_010000) do
  # These are extensions that must be enabled in order to support this database
  enable_extension "plpgsql"

  create_table "active_storage_attachments", force: :cascade do |t|
    t.string "name", null: false
    t.string "record_type", null: false
    t.bigint "record_id", null: false
    t.bigint "blob_id", null: false
    t.datetime "created_at", precision: nil, null: false
    t.index ["blob_id"], name: "index_active_storage_attachments_on_blob_id"
    t.index ["record_type", "record_id", "name", "blob_id"], name: "index_active_storage_attachments_uniqueness", unique: true
  end

  create_table "active_storage_blobs", force: :cascade do |t|
    t.string "key", null: false
    t.string "filename", null: false
    t.string "content_type"
    t.text "metadata"
    t.string "service_name", null: false
    t.bigint "byte_size", null: false
    t.string "checksum"
    t.datetime "created_at", precision: nil, null: false
    t.index ["key"], name: "active_storage_blobs_unique", unique: true
  end

  create_table "active_storage_variant_records", force: :cascade do |t|
    t.bigint "blob_id", null: false
    t.string "variation_digest", null: false
    t.index ["blob_id", "variation_digest"], name: "index_active_storage_variant_records_uniqueness", unique: true
  end

  create_table "api_rate_limits", force: :cascade do |t|
    t.string "rate_limit_key", null: false
    t.string "scope", null: false
    t.string "identifier", null: false
    t.datetime "window_start", null: false
    t.datetime "expires_at", null: false
    t.integer "count", default: 0, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["expires_at"], name: "index_api_rate_limits_on_expires_at"
    t.index ["rate_limit_key"], name: "index_api_rate_limits_on_rate_limit_key", unique: true
  end

  create_table "continents", force: :cascade do |t|
    t.string "continent_code"
    t.string "name"
    t.datetime "created_at", precision: nil, null: false
    t.datetime "updated_at", precision: nil, null: false
    t.index ["continent_code"], name: "index_continents_on_continent_code", unique: true
  end

  create_table "countries", force: :cascade do |t|
    t.string "name"
    t.string "country_code"
    t.date "schengen_start_date"
    t.datetime "created_at", precision: nil, null: false
    t.datetime "updated_at", precision: nil, null: false
    t.bigint "continent_id"
    t.boolean "EU_member_state"
    t.string "visa_required"
    t.boolean "additional_visa_waiver"
    t.text "affiliate_booking_html"
    t.string "nationality"
    t.boolean "biometric_required", default: false, null: false
    t.index ["continent_id"], name: "index_countries_on_continent_id"
    t.index ["country_code"], name: "index_countries_on_country_code", unique: true
  end

  create_table "passport_categories", force: :cascade do |t|
    t.string "code", null: false
    t.boolean "freedom_of_movement", null: false
    t.string "requirement", null: false
    t.string "revision", null: false
    t.index ["code"], name: "index_passport_categories_on_code", unique: true
  end

  create_table "people", force: :cascade do |t|
    t.bigint "user_id", null: false
    t.string "first_name", null: false
    t.string "last_name"
    t.bigint "nationality_id"
    t.boolean "is_primary", default: false, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.bigint "passport_category_id"
    t.boolean "visa_tracking_enabled"
    t.index ["nationality_id"], name: "index_people_on_nationality_id"
    t.index ["passport_category_id"], name: "index_people_on_passport_category_id"
    t.index ["user_id"], name: "index_people_on_user_id"
  end

  create_table "users", force: :cascade do |t|
    t.string "email", default: "", null: false
    t.string "encrypted_password", default: "", null: false
    t.string "reset_password_token"
    t.datetime "reset_password_sent_at", precision: nil
    t.datetime "remember_created_at", precision: nil
    t.integer "sign_in_count", default: 0, null: false
    t.datetime "current_sign_in_at", precision: nil
    t.datetime "last_sign_in_at", precision: nil
    t.string "current_sign_in_ip"
    t.string "last_sign_in_ip"
    t.datetime "created_at", precision: nil, null: false
    t.datetime "updated_at", precision: nil, null: false
    t.boolean "guest", default: false, null: false
    t.string "provider"
    t.string "uid"
    t.string "first_name"
    t.string "last_name"
    t.integer "nationality_id"
    t.datetime "calculation_claimed_at"
    t.index ["email"], name: "index_users_on_email", unique: true
    t.index ["guest", "updated_at"], name: "index_users_on_guest_updated_at"
    t.index ["nationality_id"], name: "index_users_on_nationality_id"
    t.index ["reset_password_token"], name: "index_users_on_reset_password_token", unique: true
  end

  create_table "visas", force: :cascade do |t|
    t.date "start_date"
    t.date "end_date"
    t.integer "no_entries"
    t.text "visa_type"
    t.datetime "created_at", precision: nil, null: false
    t.datetime "updated_at", precision: nil, null: false
    t.bigint "person_id", null: false
    t.index ["person_id"], name: "index_visas_on_person_id"
  end

  create_table "visits", force: :cascade do |t|
    t.date "entry_date"
    t.date "exit_date"
    t.bigint "country_id"
    t.datetime "created_at", precision: nil, null: false
    t.datetime "updated_at", precision: nil, null: false
    t.bigint "person_id", null: false
    t.index ["country_id"], name: "index_visits_on_country_id"
    t.index ["person_id"], name: "index_visits_on_person_id"
  end

  add_foreign_key "active_storage_attachments", "active_storage_blobs", column: "blob_id"
  add_foreign_key "active_storage_variant_records", "active_storage_blobs", column: "blob_id"
  add_foreign_key "countries", "continents"
  add_foreign_key "people", "countries", column: "nationality_id"
  add_foreign_key "people", "passport_categories"
  add_foreign_key "people", "users"
  add_foreign_key "visas", "people"
  add_foreign_key "visits", "countries"
  add_foreign_key "visits", "people"
end
