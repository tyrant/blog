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

ActiveRecord::Schema[8.0].define(version: 2026_12_29_000001) do
  # These are extensions that must be enabled in order to support this database
  enable_extension "pg_catalog.plpgsql"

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
    t.index ["key"], name: "index_active_storage_blobs_on_key", unique: true
  end

  create_table "active_storage_variant_records", force: :cascade do |t|
    t.bigint "blob_id", null: false
    t.string "variation_digest", null: false
    t.index ["blob_id", "variation_digest"], name: "index_active_storage_variant_records_uniqueness", unique: true
  end

  create_table "admin_passkeys", force: :cascade do |t|
    t.string "external_id", null: false
    t.text "public_key", null: false
    t.bigint "sign_count", default: 0, null: false
    t.string "nickname", null: false
    t.datetime "last_used_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["external_id"], name: "index_admin_passkeys_on_external_id", unique: true
  end

  create_table "blizzard_schedule_configs", force: :cascade do |t|
    t.jsonb "schedule", default: {}, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.integer "cooldown_hours", default: 12, null: false
    t.datetime "last_reposted_at"
    t.jsonb "data", default: {}, null: false
    t.integer "quotation_odds_pct", default: 24, null: false
    t.integer "unattached_odds_pct", default: 2, null: false
  end

  create_table "blizzard_scheduled_notes", force: :cascade do |t|
    t.string "kind", null: false
    t.bigint "categorization_id"
    t.string "uid"
    t.bigint "quotation_id"
    t.bigint "substack_id", null: false
    t.string "url", null: false
    t.datetime "trigger_at", null: false
    t.string "status", default: "scheduled", null: false
    t.text "text"
    t.datetime "checked_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["status", "trigger_at"], name: "index_blizzard_scheduled_notes_on_status_and_trigger_at"
    t.index ["substack_id"], name: "index_blizzard_scheduled_notes_on_substack_id", unique: true
  end

  create_table "blizzard_stat_snapshots", force: :cascade do |t|
    t.datetime "captured_at", null: false
    t.integer "posts", default: 0, null: false
    t.integer "entries", default: 0, null: false
    t.integer "notes", default: 0, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["captured_at"], name: "index_blizzard_stat_snapshots_on_captured_at"
  end

  create_table "blog_post_tags", force: :cascade do |t|
    t.bigint "comfy_blog_post_id", null: false
    t.bigint "tag_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["comfy_blog_post_id", "tag_id"], name: "index_blog_post_tags_on_comfy_blog_post_id_and_tag_id", unique: true
    t.index ["comfy_blog_post_id"], name: "index_blog_post_tags_on_comfy_blog_post_id"
    t.index ["tag_id"], name: "index_blog_post_tags_on_tag_id"
  end

  create_table "bluesky_sync_configs", force: :cascade do |t|
    t.string "handle"
    t.text "app_password"
    t.string "service_host", default: "https://bsky.social", null: false
    t.text "lead"
    t.text "lead_shite"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
  end

  create_table "comfy_blog_posts", force: :cascade do |t|
    t.integer "site_id", null: false
    t.string "title", null: false
    t.string "slug", null: false
    t.integer "layout_id"
    t.text "content_cache"
    t.integer "year", null: false
    t.integer "month", limit: 2, null: false
    t.boolean "is_published", default: true, null: false
    t.datetime "published_at", precision: nil, null: false
    t.datetime "created_at", precision: nil, null: false
    t.datetime "updated_at", precision: nil, null: false
    t.text "scratchpad"
    t.integer "substack_likes"
    t.string "substack_audience", default: "everyone", null: false
    t.virtual "search_vector", type: :tsvector, as: "(setweight(to_tsvector('english'::regconfig, (COALESCE(title, ''::character varying))::text), 'A'::\"char\") || setweight(to_tsvector('english'::regconfig, regexp_replace(regexp_replace(regexp_replace(COALESCE(content_cache, ''::text), '<hr[^>]*paywall.*'::text, ''::text, 'i'::text), '<[^>]+>'::text, ' '::text, 'g'::text), '&[#a-zA-Z0-9]+;'::text, ' '::text, 'g'::text)), 'B'::\"char\"))", stored: true
    t.index ["created_at"], name: "index_comfy_blog_posts_on_created_at"
    t.index ["search_vector"], name: "index_comfy_blog_posts_on_search_vector", using: :gin
    t.index ["site_id", "is_published"], name: "index_comfy_blog_posts_on_site_id_and_is_published"
    t.index ["year", "month", "slug"], name: "index_comfy_blog_posts_on_year_and_month_and_slug"
  end

  create_table "comfy_cms_categories", force: :cascade do |t|
    t.integer "site_id", null: false
    t.string "label", null: false
    t.string "categorized_type", null: false
    t.index ["site_id", "categorized_type", "label"], name: "index_cms_categories_on_site_id_and_cat_type_and_label", unique: true
  end

  create_table "comfy_cms_categorizations", force: :cascade do |t|
    t.integer "category_id", null: false
    t.string "categorized_type", null: false
    t.integer "categorized_id", null: false
    t.string "url"
    t.jsonb "data", default: {}, null: false
    t.index ["category_id", "categorized_type", "categorized_id"], name: "index_cms_categorizations_on_cat_id_and_catd_type_and_catd_id", unique: true
  end

  create_table "comfy_cms_files", force: :cascade do |t|
    t.integer "site_id", null: false
    t.string "label", default: "", null: false
    t.text "description"
    t.integer "position", default: 0, null: false
    t.datetime "created_at", precision: nil, null: false
    t.datetime "updated_at", precision: nil, null: false
    t.index ["site_id", "position"], name: "index_comfy_cms_files_on_site_id_and_position"
  end

  create_table "comfy_cms_fragments", force: :cascade do |t|
    t.string "record_type"
    t.bigint "record_id"
    t.string "identifier", null: false
    t.string "tag", default: "text", null: false
    t.text "content"
    t.boolean "boolean", default: false, null: false
    t.datetime "datetime", precision: nil
    t.datetime "created_at", precision: nil, null: false
    t.datetime "updated_at", precision: nil, null: false
    t.index ["boolean"], name: "index_comfy_cms_fragments_on_boolean"
    t.index ["datetime"], name: "index_comfy_cms_fragments_on_datetime"
    t.index ["identifier"], name: "index_comfy_cms_fragments_on_identifier"
    t.index ["record_type", "record_id"], name: "index_comfy_cms_fragments_on_record"
  end

  create_table "comfy_cms_layouts", force: :cascade do |t|
    t.integer "site_id", null: false
    t.integer "parent_id"
    t.string "app_layout"
    t.string "label", null: false
    t.string "identifier", null: false
    t.text "content"
    t.text "css"
    t.text "js"
    t.integer "position", default: 0, null: false
    t.datetime "created_at", precision: nil, null: false
    t.datetime "updated_at", precision: nil, null: false
    t.index ["parent_id", "position"], name: "index_comfy_cms_layouts_on_parent_id_and_position"
    t.index ["site_id", "identifier"], name: "index_comfy_cms_layouts_on_site_id_and_identifier", unique: true
  end

  create_table "comfy_cms_pages", force: :cascade do |t|
    t.integer "site_id", null: false
    t.integer "layout_id"
    t.integer "parent_id"
    t.integer "target_page_id"
    t.string "label", null: false
    t.string "slug"
    t.string "full_path", null: false
    t.text "content_cache"
    t.integer "position", default: 0, null: false
    t.integer "children_count", default: 0, null: false
    t.boolean "is_published", default: true, null: false
    t.datetime "created_at", precision: nil, null: false
    t.datetime "updated_at", precision: nil, null: false
    t.index ["is_published"], name: "index_comfy_cms_pages_on_is_published"
    t.index ["parent_id", "position"], name: "index_comfy_cms_pages_on_parent_id_and_position"
    t.index ["site_id", "full_path"], name: "index_comfy_cms_pages_on_site_id_and_full_path"
  end

  create_table "comfy_cms_revisions", force: :cascade do |t|
    t.string "record_type", null: false
    t.integer "record_id", null: false
    t.text "data"
    t.datetime "created_at", precision: nil
    t.index ["record_type", "record_id", "created_at"], name: "index_cms_revisions_on_rtype_and_rid_and_created_at"
  end

  create_table "comfy_cms_sites", force: :cascade do |t|
    t.string "label", null: false
    t.string "identifier", null: false
    t.string "hostname", null: false
    t.string "path"
    t.string "locale", default: "en", null: false
    t.datetime "created_at", precision: nil, null: false
    t.datetime "updated_at", precision: nil, null: false
    t.index ["hostname"], name: "index_comfy_cms_sites_on_hostname"
  end

  create_table "comfy_cms_snippets", force: :cascade do |t|
    t.integer "site_id", null: false
    t.string "label", null: false
    t.string "identifier", null: false
    t.text "content"
    t.integer "position", default: 0, null: false
    t.datetime "created_at", precision: nil, null: false
    t.datetime "updated_at", precision: nil, null: false
    t.index ["site_id", "identifier"], name: "index_comfy_cms_snippets_on_site_id_and_identifier", unique: true
    t.index ["site_id", "position"], name: "index_comfy_cms_snippets_on_site_id_and_position"
  end

  create_table "comfy_cms_translations", force: :cascade do |t|
    t.string "locale", null: false
    t.integer "page_id", null: false
    t.integer "layout_id"
    t.string "label", null: false
    t.text "content_cache"
    t.boolean "is_published", default: true, null: false
    t.datetime "created_at", precision: nil, null: false
    t.datetime "updated_at", precision: nil, null: false
    t.index ["is_published"], name: "index_comfy_cms_translations_on_is_published"
    t.index ["locale"], name: "index_comfy_cms_translations_on_locale"
    t.index ["page_id"], name: "index_comfy_cms_translations_on_page_id"
  end

  create_table "job_progresses", force: :cascade do |t|
    t.string "key", null: false
    t.string "label", null: false
    t.integer "total", default: 0, null: false
    t.integer "completed", default: 0, null: false
    t.string "status", default: "running", null: false
    t.string "detail"
    t.datetime "started_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["key"], name: "index_job_progresses_on_key", unique: true
  end

  create_table "mailkick_subscriptions", force: :cascade do |t|
    t.string "subscriber_type"
    t.bigint "subscriber_id"
    t.string "list"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["subscriber_type", "subscriber_id", "list"], name: "index_mailkick_subscriptions_on_subscriber_and_list", unique: true
  end

  create_table "reply_drafter_configs", force: :cascade do |t|
    t.text "instructions"
    t.integer "count", default: 6, null: false
    t.string "split", default: "balanced", null: false
    t.string "length", default: "2", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "model", default: "claude-sonnet-5-5", null: false
  end

  create_table "solid_queue_blocked_executions", force: :cascade do |t|
    t.bigint "job_id", null: false
    t.string "queue_name", null: false
    t.integer "priority", default: 0, null: false
    t.string "concurrency_key", null: false
    t.datetime "expires_at", null: false
    t.datetime "created_at", null: false
    t.index ["concurrency_key", "priority", "job_id"], name: "index_solid_queue_blocked_executions_for_release"
    t.index ["expires_at", "concurrency_key"], name: "index_solid_queue_blocked_executions_for_maintenance"
    t.index ["job_id"], name: "index_solid_queue_blocked_executions_on_job_id", unique: true
  end

  create_table "solid_queue_claimed_executions", force: :cascade do |t|
    t.bigint "job_id", null: false
    t.bigint "process_id"
    t.datetime "created_at", null: false
    t.index ["job_id"], name: "index_solid_queue_claimed_executions_on_job_id", unique: true
    t.index ["process_id", "job_id"], name: "index_solid_queue_claimed_executions_on_process_id_and_job_id"
  end

  create_table "solid_queue_failed_executions", force: :cascade do |t|
    t.bigint "job_id", null: false
    t.text "error"
    t.datetime "created_at", null: false
    t.index ["job_id"], name: "index_solid_queue_failed_executions_on_job_id", unique: true
  end

  create_table "solid_queue_jobs", force: :cascade do |t|
    t.string "queue_name", null: false
    t.string "class_name", null: false
    t.text "arguments"
    t.integer "priority", default: 0, null: false
    t.string "active_job_id"
    t.datetime "scheduled_at"
    t.datetime "finished_at"
    t.string "concurrency_key"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["active_job_id"], name: "index_solid_queue_jobs_on_active_job_id"
    t.index ["class_name"], name: "index_solid_queue_jobs_on_class_name"
    t.index ["finished_at"], name: "index_solid_queue_jobs_on_finished_at"
    t.index ["queue_name", "finished_at"], name: "index_solid_queue_jobs_for_filtering"
    t.index ["scheduled_at", "finished_at"], name: "index_solid_queue_jobs_for_alerting"
  end

  create_table "solid_queue_pauses", force: :cascade do |t|
    t.string "queue_name", null: false
    t.datetime "created_at", null: false
    t.index ["queue_name"], name: "index_solid_queue_pauses_on_queue_name", unique: true
  end

  create_table "solid_queue_processes", force: :cascade do |t|
    t.string "kind", null: false
    t.datetime "last_heartbeat_at", null: false
    t.bigint "supervisor_id"
    t.integer "pid", null: false
    t.string "hostname"
    t.text "metadata"
    t.datetime "created_at", null: false
    t.string "name", null: false
    t.index ["last_heartbeat_at"], name: "index_solid_queue_processes_on_last_heartbeat_at"
    t.index ["name", "supervisor_id"], name: "index_solid_queue_processes_on_name_and_supervisor_id", unique: true
    t.index ["supervisor_id"], name: "index_solid_queue_processes_on_supervisor_id"
  end

  create_table "solid_queue_ready_executions", force: :cascade do |t|
    t.bigint "job_id", null: false
    t.string "queue_name", null: false
    t.integer "priority", default: 0, null: false
    t.datetime "created_at", null: false
    t.index ["job_id"], name: "index_solid_queue_ready_executions_on_job_id", unique: true
    t.index ["priority", "job_id"], name: "index_solid_queue_poll_all"
    t.index ["queue_name", "priority", "job_id"], name: "index_solid_queue_poll_by_queue"
  end

  create_table "solid_queue_recurring_executions", force: :cascade do |t|
    t.bigint "job_id", null: false
    t.string "task_key", null: false
    t.datetime "run_at", null: false
    t.datetime "created_at", null: false
    t.index ["job_id"], name: "index_solid_queue_recurring_executions_on_job_id", unique: true
    t.index ["task_key", "run_at"], name: "index_solid_queue_recurring_executions_on_task_key_and_run_at", unique: true
  end

  create_table "solid_queue_recurring_tasks", force: :cascade do |t|
    t.string "key", null: false
    t.string "schedule", null: false
    t.string "command", limit: 2048
    t.string "class_name"
    t.text "arguments"
    t.string "queue_name"
    t.integer "priority", default: 0
    t.boolean "static", default: true, null: false
    t.text "description"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["key"], name: "index_solid_queue_recurring_tasks_on_key", unique: true
    t.index ["static"], name: "index_solid_queue_recurring_tasks_on_static"
  end

  create_table "solid_queue_scheduled_executions", force: :cascade do |t|
    t.bigint "job_id", null: false
    t.string "queue_name", null: false
    t.integer "priority", default: 0, null: false
    t.datetime "scheduled_at", null: false
    t.datetime "created_at", null: false
    t.index ["job_id"], name: "index_solid_queue_scheduled_executions_on_job_id", unique: true
    t.index ["scheduled_at", "priority", "job_id"], name: "index_solid_queue_dispatch_all"
  end

  create_table "solid_queue_semaphores", force: :cascade do |t|
    t.string "key", null: false
    t.integer "value", default: 1, null: false
    t.datetime "expires_at", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["expires_at"], name: "index_solid_queue_semaphores_on_expires_at"
    t.index ["key", "value"], name: "index_solid_queue_semaphores_on_key_and_value"
    t.index ["key"], name: "index_solid_queue_semaphores_on_key", unique: true
  end

  create_table "substack_engagements", force: :cascade do |t|
    t.bigint "user_id", null: false
    t.string "handle"
    t.string "name"
    t.string "content_key", null: false
    t.string "kind", null: false
    t.datetime "occurred_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["user_id", "content_key", "kind"], name: "index_substack_engagements_on_user_id_and_content_key_and_kind", unique: true
  end

  create_table "substack_favourite_items", force: :cascade do |t|
    t.bigint "substack_user_id", null: false
    t.string "entity_key", null: false
    t.string "kind", null: false
    t.string "url", null: false
    t.string "title"
    t.text "excerpt"
    t.datetime "published_at", null: false
    t.boolean "liked", default: false, null: false
    t.boolean "restacked", default: false, null: false
    t.datetime "dismissed_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["entity_key"], name: "index_substack_favourite_items_on_entity_key", unique: true
    t.index ["published_at"], name: "index_substack_favourite_items_on_published_at"
    t.index ["substack_user_id"], name: "index_substack_favourite_items_on_substack_user_id"
  end

  create_table "substack_pending_publishes", force: :cascade do |t|
    t.bigint "draft_id", null: false
    t.string "title"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "publication_host"
    t.index ["draft_id"], name: "index_substack_pending_publishes_on_draft_id", unique: true
  end

  create_table "substack_publications", force: :cascade do |t|
    t.string "key", null: false
    t.string "name", null: false
    t.string "publication_host"
    t.string "category_label", null: false
    t.text "subtitle"
    t.text "subtitle_variables_json"
    t.jsonb "footer_json"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["category_label"], name: "index_substack_publications_on_category_label", unique: true
    t.index ["key"], name: "index_substack_publications_on_key", unique: true
  end

  create_table "substack_quotations", force: :cascade do |t|
    t.text "quotation", null: false
    t.string "comment_url"
    t.string "post_url"
    t.string "post_title"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "post_image_url"
    t.bigint "post_id"
    t.jsonb "post_embed"
    t.integer "position"
    t.boolean "previewable", default: false, null: false
    t.jsonb "notes", default: [], null: false
    t.bigint "substack_user_id"
    t.boolean "share", default: true, null: false
    t.string "platform", default: "substack", null: false
    t.string "topics", default: [], null: false, array: true
    t.string "author_name"
    t.string "author_url"
    t.string "author_image_url"
    t.index ["substack_user_id"], name: "index_substack_quotations_on_substack_user_id"
  end

  create_table "substack_replies", force: :cascade do |t|
    t.string "target_url", null: false
    t.string "comment_url", null: false
    t.datetime "replied_at", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.text "target_preview"
    t.text "reply_preview"
    t.string "ancestor_path"
    t.bigint "substack_user_id"
    t.index ["comment_url"], name: "index_substack_replies_on_comment_url", unique: true
    t.index ["replied_at"], name: "index_substack_replies_on_replied_at"
    t.index ["substack_user_id"], name: "index_substack_replies_on_substack_user_id"
  end

  create_table "substack_subscribe_backs", force: :cascade do |t|
    t.bigint "user_id", null: false
    t.string "handle"
    t.string "name"
    t.string "status", default: "pending", null: false
    t.integer "attempts", default: 0, null: false
    t.string "error"
    t.string "publication_name"
    t.string "publication_subdomain"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["status"], name: "index_substack_subscribe_backs_on_status"
    t.index ["user_id"], name: "index_substack_subscribe_backs_on_user_id", unique: true
  end

  create_table "substack_subscriptions", force: :cascade do |t|
    t.bigint "subscription_id", null: false
    t.bigint "publication_id", null: false
    t.string "publication_name"
    t.string "publication_subdomain"
    t.string "publication_custom_domain"
    t.bigint "author_id"
    t.string "author_handle"
    t.string "author_name"
    t.string "membership_state"
    t.datetime "subscribed_at"
    t.boolean "follows_me"
    t.boolean "subscribes_to_me"
    t.integer "author_follower_count"
    t.datetime "checked_at"
    t.string "check_error"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["author_id"], name: "index_substack_subscriptions_on_author_id"
    t.index ["subscription_id"], name: "index_substack_subscriptions_on_subscription_id", unique: true
  end

  create_table "substack_sync_configs", force: :cascade do |t|
    t.text "session_cookie"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "publication_host"
    t.bigint "author_id"
    t.text "subtitle"
    t.jsonb "footer_json"
    t.jsonb "default_tags"
    t.boolean "quotation_rotation_enabled", default: false, null: false
    t.integer "quotation_rotation_days", default: 7, null: false
    t.datetime "quotations_rotated_at"
    t.bigint "reviews_draft_id"
    t.boolean "session_healthy", default: true, null: false
    t.datetime "session_checked_at"
    t.string "session_error"
    t.text "subtitle_variables_json"
    t.jsonb "reviews_extra_draft_ids", default: [], null: false
    t.integer "reviews_page_size", default: 20, null: false
    t.jsonb "reviews_page_fingerprints", default: {}, null: false
    t.bigint "section_id"
    t.string "section_name"
    t.string "section_tag", default: "Whimsy", null: false
    t.boolean "subscribe_back_enabled", default: false, null: false
    t.datetime "subscribe_back_scanned_at"
    t.string "subscribe_back_error"
  end

  create_table "substack_users", force: :cascade do |t|
    t.bigint "user_id"
    t.string "handle"
    t.string "name"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "pronouns", default: "they/them", null: false
    t.boolean "favourite", default: false, null: false
    t.string "photo_url"
    t.jsonb "top_posts", default: [], null: false
    t.datetime "top_posts_checked_at"
    t.index "lower((handle)::text)", name: "index_substack_users_on_lower_handle", unique: true, where: "(handle IS NOT NULL)"
    t.index ["favourite"], name: "index_substack_users_on_favourite", where: "favourite"
    t.index ["user_id"], name: "index_substack_users_on_user_id", unique: true, where: "(user_id IS NOT NULL)"
  end

  create_table "tags", force: :cascade do |t|
    t.string "name", null: false
    t.string "substack_tag_id"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index "lower((name)::text)", name: "index_tags_on_lower_name", unique: true
    t.index ["substack_tag_id"], name: "index_tags_on_substack_tag_id", unique: true, where: "(substack_tag_id IS NOT NULL)"
  end

  create_table "users", force: :cascade do |t|
    t.string "email"
    t.string "name"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["email"], name: "index_users_on_email"
    t.index ["name"], name: "index_users_on_name"
  end

  create_table "versions", force: :cascade do |t|
    t.string "whodunnit"
    t.datetime "created_at"
    t.bigint "item_id", null: false
    t.string "item_type", null: false
    t.string "event", null: false
    t.text "object"
    t.index ["item_type", "item_id"], name: "index_versions_on_item_type_and_item_id"
  end

  add_foreign_key "active_storage_attachments", "active_storage_blobs", column: "blob_id"
  add_foreign_key "active_storage_variant_records", "active_storage_blobs", column: "blob_id"
  add_foreign_key "blog_post_tags", "comfy_blog_posts"
  add_foreign_key "blog_post_tags", "tags"
  add_foreign_key "solid_queue_blocked_executions", "solid_queue_jobs", column: "job_id", on_delete: :cascade
  add_foreign_key "solid_queue_claimed_executions", "solid_queue_jobs", column: "job_id", on_delete: :cascade
  add_foreign_key "solid_queue_failed_executions", "solid_queue_jobs", column: "job_id", on_delete: :cascade
  add_foreign_key "solid_queue_ready_executions", "solid_queue_jobs", column: "job_id", on_delete: :cascade
  add_foreign_key "solid_queue_recurring_executions", "solid_queue_jobs", column: "job_id", on_delete: :cascade
  add_foreign_key "solid_queue_scheduled_executions", "solid_queue_jobs", column: "job_id", on_delete: :cascade
  add_foreign_key "substack_favourite_items", "substack_users"
  add_foreign_key "substack_quotations", "substack_users"
  add_foreign_key "substack_replies", "substack_users"
end
