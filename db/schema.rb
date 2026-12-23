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

ActiveRecord::Schema[8.1].define(version: 2026_12_22_120000) do
  create_table "admin_course_notes", charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.integer "courses_id"
    t.string "title"
    t.text "text"
    t.string "edited_by"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["courses_id"], name: "index_admin_course_notes_on_courses_id"
  end

  create_table "ai_detection_samples", charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.string "sample_name", null: false
    t.integer "wiki_id"
    t.integer "rev_id"
    t.integer "from_rev_id"
    t.boolean "diff_mode", default: true, null: false
    t.string "url"
    t.integer "article_id"
    t.integer "course_id"
    t.string "campaign_slug"
    t.integer "namespace"
    t.string "ground_truth"
    t.string "provenance"
    t.text "notes"
    t.text "factors"
    t.text "plain_text", size: :medium
    t.string "text_sha256", limit: 64
    t.integer "word_count"
    t.text "metadata"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.text "source_text", size: :medium
    t.string "source_format"
    t.index ["sample_name", "text_sha256"], name: "ai_detection_samples_by_text"
    t.index ["sample_name"], name: "index_ai_detection_samples_on_sample_name"
  end

  create_table "alerts", id: :integer, charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.integer "course_id"
    t.integer "user_id"
    t.integer "article_id"
    t.integer "revision_id"
    t.string "type"
    t.datetime "email_sent_at", precision: nil
    t.datetime "created_at", precision: nil, null: false
    t.datetime "updated_at", precision: nil, null: false
    t.text "message"
    t.integer "target_user_id"
    t.integer "subject_id"
    t.boolean "resolved", default: false
    t.text "details"
    t.index ["article_id"], name: "index_alerts_on_article_id"
    t.index ["course_id"], name: "index_alerts_on_course_id"
    t.index ["revision_id"], name: "index_alerts_on_revision_id"
    t.index ["target_user_id"], name: "index_alerts_on_target_user_id"
    t.index ["user_id"], name: "index_alerts_on_user_id"
  end

  create_table "article_audit_check_results", charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.bigint "article_audit_id", null: false
    t.string "check_key", null: false
    t.string "check_version"
    t.string "engine"
    t.string "status", default: "running", null: false
    t.text "error"
    t.text "findings", size: :medium
    t.text "artifacts", size: :medium
    t.text "usage"
    t.integer "duration_ms"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["article_audit_id"], name: "index_article_audit_check_results_on_article_audit_id"
  end

  create_table "article_audit_finding_feedbacks", charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.bigint "article_audit_check_result_id", null: false
    t.integer "finding_index", null: false
    t.bigint "user_id", null: false
    t.string "accurate"
    t.text "accurate_comment"
    t.string "show_to_participants"
    t.text "show_to_participants_comment"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["article_audit_check_result_id", "finding_index", "user_id"], name: "index_article_audit_finding_feedbacks_on_finding_and_user", unique: true
    t.index ["user_id"], name: "index_article_audit_finding_feedbacks_on_user_id"
  end

  create_table "article_audits", charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.integer "wiki_id", null: false
    t.integer "mw_rev_id", null: false
    t.integer "mw_page_id"
    t.integer "namespace"
    t.string "article_title"
    t.string "url", limit: 1000
    t.integer "article_id"
    t.integer "requester_id"
    t.integer "course_id"
    t.integer "user_id"
    t.string "status", default: "queued", null: false
    t.text "error"
    t.text "usage"
    t.datetime "started_at"
    t.datetime "completed_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["requester_id"], name: "index_article_audits_on_requester_id"
    t.index ["wiki_id", "mw_rev_id"], name: "index_article_audits_on_wiki_id_and_mw_rev_id"
  end

  create_table "article_course_timeslices", charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.integer "course_id", null: false
    t.integer "article_id", null: false
    t.datetime "start"
    t.datetime "end"
    t.integer "character_sum", default: 0
    t.integer "references_count", default: 0
    t.integer "revision_count", default: 0
    t.text "user_ids"
    t.boolean "new_article", default: false
    t.boolean "tracked", default: true
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.datetime "first_revision"
    t.index ["article_id", "course_id", "start", "end"], name: "article_course_timeslice_by_article_course_start_and_end", unique: true
    t.index ["course_id", "updated_at", "article_id"], name: "article_course_timeslice_by_updated_at"
  end

  create_table "article_course_user_wiki_timeslices", charset: "utf8mb4", collation: "utf8mb4_general_ci", force: :cascade do |t|
    t.integer "article_id", null: false
    t.integer "character_sum", default: 0
    t.integer "course_id", null: false
    t.datetime "created_at", null: false
    t.datetime "end"
    t.datetime "first_revision"
    t.boolean "needs_update", default: false
    t.boolean "new_article", default: false
    t.integer "references_count", default: 0
    t.integer "revision_count", default: 0
    t.datetime "start"
    t.text "stats"
    t.boolean "tracked", default: true
    t.datetime "updated_at", null: false
    t.integer "user_id", null: false
    t.integer "wiki_id", null: false
    t.index ["course_id", "article_id", "user_id", "wiki_id", "start", "end"], name: "index_acuwt_unique", unique: true
    t.index ["course_id", "updated_at", "article_id"], name: "index_acuwt_on_course_id_updated_at_and_article_id"
    t.index ["course_id", "user_id"], name: "index_acuwt_on_course_id_and_user_id"
    t.index ["course_id", "wiki_id"], name: "index_acuwt_on_course_id_and_wiki_id"
    t.index ["needs_update", "course_id"], name: "index_acuwt_on_needs_update_and_course_id"
  end

  create_table "articles", id: :integer, charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.string "title"
    t.datetime "created_at", precision: nil
    t.datetime "updated_at", precision: nil
    t.date "views_updated_at"
    t.integer "namespace"
    t.string "rating"
    t.datetime "rating_updated_at", precision: nil
    t.boolean "deleted", default: false
    t.string "language", limit: 10
    t.float "average_views"
    t.date "average_views_updated_at"
    t.integer "wiki_id"
    t.integer "mw_page_id"
    t.virtual "index_hash", type: :string, as: "if(`deleted`,NULL,concat(`mw_page_id`,_utf8mb4'-',`wiki_id`))", stored: true
    t.index ["index_hash"], name: "index_articles_on_index_hash", unique: true
    t.index ["mw_page_id"], name: "index_articles_on_mw_page_id"
    t.index ["id", "namespace"], name: "index_articles_on_id_and_namespace"
    t.index ["namespace", "wiki_id", "title"], name: "index_articles_on_namespace_and_wiki_id_and_title"
  end

  create_table "articles_courses", id: :integer, charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.datetime "created_at", precision: nil
    t.datetime "updated_at", precision: nil
    t.integer "article_id"
    t.integer "course_id"
    t.bigint "view_count", default: 0
    t.integer "character_sum", default: 0
    t.boolean "new_article", default: false
    t.integer "references_count", default: 0
    t.boolean "tracked", default: true
    t.text "user_ids"
    t.datetime "first_revision"
    t.float "average_views"
    t.date "average_views_updated_at"
    t.index ["article_id"], name: "index_articles_courses_on_article_id"
    t.index ["course_id", "article_id"], name: "index_articles_courses_on_course_id_and_article_id", unique: true
  end

  create_table "assignment_suggestions", charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.text "text"
    t.bigint "assignment_id"
    t.datetime "created_at", precision: nil, null: false
    t.datetime "updated_at", precision: nil, null: false
    t.integer "user_id"
    t.boolean "addressed", default: false, null: false
    t.index ["assignment_id"], name: "index_assignment_suggestions_on_assignment_id"
  end

  create_table "assignments", id: :integer, charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.datetime "created_at", precision: nil
    t.datetime "updated_at", precision: nil
    t.integer "user_id"
    t.integer "course_id"
    t.integer "article_id"
    t.string "article_title"
    t.integer "role"
    t.integer "wiki_id"
    t.text "sandbox_url"
    t.text "flags"
    t.index ["course_id", "user_id"], name: "index_assignments_on_course_id_and_user_id"
    t.index ["course_id"], name: "index_assignments_on_course_id"
  end

  create_table "backups", charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.datetime "scheduled_at"
    t.datetime "start"
    t.datetime "end"
    t.string "status"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
  end

  create_table "blocks", id: :integer, charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.integer "kind"
    t.text "content"
    t.integer "week_id"
    t.datetime "created_at", precision: nil
    t.datetime "updated_at", precision: nil
    t.string "title"
    t.integer "order"
    t.date "due_date"
    t.text "training_module_ids"
    t.integer "points"
    t.index ["week_id"], name: "index_blocks_on_week_id"
  end

  create_table "campaigns", id: :integer, charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.string "title"
    t.string "slug"
    t.string "url"
    t.datetime "created_at", precision: nil
    t.datetime "updated_at", precision: nil
    t.text "description"
    t.datetime "start", precision: nil
    t.datetime "end", precision: nil
    t.text "template_description"
    t.string "default_course_type"
    t.string "default_passcode"
    t.boolean "register_accounts", default: false
  end

  create_table "campaigns_courses", id: :integer, charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.integer "campaign_id"
    t.integer "course_id"
    t.datetime "created_at", precision: nil
    t.datetime "updated_at", precision: nil
    t.index ["campaign_id"], name: "index_campaigns_courses_on_campaign_id"
    t.index ["course_id", "campaign_id"], name: "index_campaigns_courses_on_course_id_and_campaign_id", unique: true
  end

  create_table "campaigns_survey_assignments", id: false, charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.integer "survey_assignment_id"
    t.integer "campaign_id"
    t.index ["campaign_id"], name: "index_campaigns_survey_assignments_on_campaign_id"
    t.index ["survey_assignment_id"], name: "index_campaigns_survey_assignments_on_survey_assignment_id"
  end

  create_table "campaigns_users", id: :integer, charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.integer "campaign_id"
    t.integer "user_id"
    t.integer "role", default: 0
    t.datetime "created_at", precision: nil, null: false
    t.datetime "updated_at", precision: nil, null: false
    t.index ["campaign_id"], name: "index_campaigns_users_on_campaign_id"
    t.index ["user_id"], name: "index_campaigns_users_on_user_id"
  end

  create_table "categories", charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.integer "wiki_id"
    t.text "article_titles", size: :medium
    t.string "name"
    t.integer "depth", default: 0
    t.datetime "created_at", precision: nil, null: false
    t.datetime "updated_at", precision: nil, null: false
    t.string "source", default: "category"
    t.index ["name"], name: "index_categories_on_name"
    t.index ["wiki_id", "name", "depth", "source"], name: "index_categories_on_wiki_id_and_name_and_depth_and_source", unique: true
    t.index ["wiki_id"], name: "index_categories_on_wiki_id"
  end

  create_table "categories_courses", charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.integer "category_id"
    t.integer "course_id"
    t.datetime "created_at", precision: nil, null: false
    t.datetime "updated_at", precision: nil, null: false
    t.index ["category_id"], name: "index_categories_courses_on_category_id"
    t.index ["course_id", "category_id"], name: "index_categories_courses_on_course_id_and_category_id", unique: true
    t.index ["course_id"], name: "index_categories_courses_on_course_id"
  end

  create_table "commons_uploads", id: :integer, charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.integer "user_id"
    t.string "file_name", limit: 2000
    t.datetime "uploaded_at", precision: nil
    t.integer "usage_count"
    t.datetime "created_at", precision: nil
    t.datetime "updated_at", precision: nil
    t.string "thumburl", limit: 2000
    t.string "thumbwidth"
    t.string "thumbheight"
    t.boolean "deleted", default: false
    t.index ["user_id"], name: "index_commons_uploads_on_user_id"
  end

  create_table "confidential_course_details", charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.integer "course_id", null: false
    t.integer "sequence", null: false
    t.string "real_title"
    t.string "real_school"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["course_id"], name: "index_confidential_course_details_on_course_id", unique: true
    t.index ["sequence"], name: "index_confidential_course_details_on_sequence", unique: true
  end

  create_table "course_application_forms", charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.integer "course_id", null: false
    t.boolean "open", default: false, null: false
    t.text "intro"
    t.text "question_group_ids"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.text "acceptance_email"
    t.index ["course_id"], name: "index_course_application_forms_on_course_id", unique: true
  end

  create_table "course_applications", charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.integer "course_id", null: false
    t.integer "user_id", null: false
    t.integer "status", default: 0, null: false
    t.integer "decided_by_id"
    t.datetime "decided_at"
    t.text "staff_notes"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "salesforce_contact_id"
    t.string "salesforce_course_contact_id"
    t.index ["course_id", "user_id"], name: "index_course_applications_on_course_id_and_user_id", unique: true
    t.index ["user_id"], name: "index_course_applications_on_user_id"
  end

  create_table "course_stats", charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.text "stats_hash"
    t.integer "course_id"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["course_id"], name: "index_course_stats_on_course_id"
  end

  create_table "course_user_wiki_timeslices", charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.integer "course_id", null: false
    t.integer "user_id", null: false
    t.integer "wiki_id", null: false
    t.datetime "start"
    t.datetime "end"
    t.integer "character_sum_ms", default: 0
    t.integer "character_sum_us", default: 0
    t.integer "character_sum_draft", default: 0
    t.integer "references_count", default: 0
    t.integer "revision_count", default: 0
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["course_id", "user_id", "wiki_id", "start", "end"], name: "course_user_wiki_timeslice_by_course_user_wiki_start_and_end", unique: true
  end

  create_table "course_wiki_namespaces", charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.integer "namespace"
    t.bigint "courses_wikis_id"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["courses_wikis_id"], name: "index_course_wiki_namespaces_on_courses_wikis_id"
  end

  create_table "course_wiki_timeslices", charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.integer "course_id", null: false
    t.integer "wiki_id", null: false
    t.datetime "start"
    t.datetime "end"
    t.integer "character_sum", default: 0
    t.integer "references_count", default: 0
    t.integer "revision_count", default: 0
    t.text "stats"
    t.datetime "last_mw_rev_datetime"
    t.boolean "needs_update", default: false
    t.boolean "needs_reaggregation", default: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.integer "mw_rev_count", default: 0
    t.index ["course_id", "wiki_id", "start", "end"], name: "course_wiki_timeslice_by_course_wiki_start_and_end", unique: true
  end

  create_table "courses", id: :integer, charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.string "title"
    t.datetime "created_at", precision: nil
    t.datetime "updated_at", precision: nil
    t.datetime "start", precision: nil
    t.datetime "end", precision: nil
    t.string "school"
    t.string "term"
    t.integer "character_sum", default: 0
    t.bigint "view_sum", default: 0
    t.integer "user_count", default: 0
    t.integer "article_count", default: 0
    t.integer "revision_count", default: 0
    t.string "slug"
    t.string "subject"
    t.integer "expected_students"
    t.text "description"
    t.boolean "submitted", default: false
    t.string "passcode"
    t.datetime "timeline_start", precision: nil
    t.datetime "timeline_end", precision: nil
    t.string "day_exceptions", limit: 2000, default: ""
    t.string "weekdays", default: "0000000"
    t.integer "new_article_count", default: 0
    t.boolean "no_day_exceptions", default: false
    t.integer "trained_count", default: 0
    t.integer "cloned_status"
    t.string "type", default: "ClassroomProgramCourse"
    t.integer "upload_count", default: 0
    t.integer "uploads_in_use_count", default: 0
    t.integer "upload_usages_count", default: 0
    t.string "syllabus_file_name"
    t.string "syllabus_content_type"
    t.bigint "syllabus_file_size"
    t.datetime "syllabus_updated_at", precision: nil
    t.integer "home_wiki_id"
    t.integer "recent_revision_count", default: 0
    t.boolean "needs_update", default: false
    t.string "chatroom_id"
    t.text "flags"
    t.string "level"
    t.boolean "private", default: false
    t.boolean "withdrawn", default: false
    t.integer "references_count", default: 0
    t.string "grant_id"
    t.index ["slug"], name: "index_courses_on_slug", unique: true
  end

  create_table "courses_users", id: :integer, charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.datetime "created_at", precision: nil
    t.datetime "updated_at", precision: nil
    t.integer "course_id"
    t.integer "user_id"
    t.integer "character_sum_ms", default: 0
    t.integer "character_sum_us", default: 0
    t.integer "revision_count", default: 0
    t.string "assigned_article_title"
    t.integer "role", default: 0
    t.integer "recent_revisions", default: 0
    t.integer "character_sum_draft", default: 0
    t.string "real_name"
    t.string "role_description"
    t.integer "total_uploads"
    t.integer "references_count", default: 0
    t.boolean "retained_after_course"
    t.datetime "retained_after_course_checked_at"
    t.index ["course_id", "user_id", "role"], name: "index_courses_users_on_course_id_and_user_id_and_role", unique: true
    t.index ["course_id"], name: "index_courses_users_on_course_id"
    t.index ["user_id"], name: "index_courses_users_on_user_id"
  end

  create_table "courses_wikis", charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.integer "course_id"
    t.integer "wiki_id"
    t.datetime "created_at", precision: nil, null: false
    t.datetime "updated_at", precision: nil, null: false
    t.index ["course_id", "wiki_id"], name: "index_courses_wikis_on_course_id_and_wiki_id", unique: true
    t.index ["course_id"], name: "index_courses_wikis_on_course_id"
    t.index ["wiki_id"], name: "index_courses_wikis_on_wiki_id"
  end

  create_table "experiment_courses_users", charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.string "experiment_slug", null: false
    t.integer "courses_user_id", null: false
    t.integer "status", null: false
    t.datetime "userscript_installed_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["courses_user_id"], name: "index_experiment_courses_users_on_courses_user_id"
    t.index ["experiment_slug", "courses_user_id"], name: "index_experiment_courses_users_on_slug_and_courses_user", unique: true
  end

  create_table "facilitator_stats", charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.date "snapshot_date", null: false
    t.integer "user_id", null: false
    t.integer "total_programs_count", default: 0
    t.integer "active_programs_count", default: 0
    t.integer "total_edits", default: 0
    t.integer "new_editors_count", default: 0
    t.integer "new_editors_count_with_preregistration", default: 0
    t.integer "retained_new_editors_count", default: 0
    t.integer "total_students_count", default: 0
    t.bigint "total_characters_added", default: 0
    t.boolean "active_in_last_year", default: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["snapshot_date", "user_id"], name: "index_facilitator_stats_on_snapshot_date_and_user_id", unique: true
    t.index ["user_id"], name: "index_facilitator_stats_on_user_id"
  end

  create_table "faqs", charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "title", null: false
    t.text "content"
  end

  create_table "feedback_form_responses", id: :integer, charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.string "subject"
    t.text "body"
    t.integer "user_id"
    t.datetime "created_at", precision: nil
  end

  create_table "hallucination_checks", charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.integer "wiki_id"
    t.integer "mw_rev_id"
    t.string "url", limit: 1000
    t.integer "requester_id"
    t.string "status", default: "queued", null: false
    t.text "document", size: :medium, null: false
    t.integer "word_count"
    t.integer "reference_count"
    t.text "result", size: :medium
    t.text "error"
    t.datetime "started_at"
    t.datetime "completed_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
  end

  create_table "lti_consumer_keys", charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.string "key", null: false
    t.text "secret", null: false
    t.integer "course_id", null: false
    t.integer "user_id", null: false
    t.string "lms_instance_guid"
    t.datetime "activated_at"
    t.datetime "last_launch_at"
    t.boolean "active", default: true, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["course_id"], name: "index_lti_consumer_keys_on_course_id"
    t.index ["key"], name: "index_lti_consumer_keys_on_key", unique: true
  end

  create_table "lti_contexts", charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.string "user_lti_id", null: false
    t.string "context_id"
    t.string "lms_id", null: false
    t.string "lms_family"
    t.integer "user_id"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.integer "lti_course_binding_id"
    t.text "roles"
    t.datetime "linked_at"
    t.string "lms_membership_status"
    t.index ["lti_course_binding_id", "user_id"], name: "index_lti_contexts_on_binding_and_user", unique: true
    t.index ["user_id"], name: "index_lti_contexts_on_user_id"
    t.index ["user_lti_id", "lti_course_binding_id"], name: "index_lti_contexts_on_user_lti_id_and_binding", unique: true
  end

  create_table "lti_course_bindings", id: :integer, charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.integer "course_id"
    t.string "lms_id", null: false
    t.string "lms_family"
    t.string "lms_context_id", null: false
    t.string "lms_resource_link_id", null: false
    t.string "lms_context_title"
    t.string "lms_platform_url"
    t.text "ltiaas_service_credentials"
    t.string "nrps_url"
    t.string "ags_lineitems_url"
    t.datetime "last_roster_sync_at"
    t.text "last_roster_sync_error"
    t.datetime "last_grade_sync_at"
    t.text "last_grade_sync_error"
    t.datetime "last_grade_sync_attempt_at"
    t.string "lti_version", default: "1.3.0", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["course_id"], name: "index_lti_course_bindings_on_course_id_unique", unique: true
    t.index ["lms_id", "lms_context_id"], name: "index_lti_course_bindings_on_lms_context", unique: true
  end

  create_table "lti_launch_nonces", charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.integer "lti_consumer_key_id", null: false
    t.string "nonce", null: false
    t.datetime "created_at", null: false
    t.index ["created_at"], name: "index_lti_launch_nonces_on_created_at"
    t.index ["lti_consumer_key_id", "nonce"], name: "index_lti_launch_nonces_on_key_and_nonce", unique: true
  end

  create_table "lti_legacy_launches", charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.string "token", null: false
    t.text "idtoken", null: false
    t.datetime "expires_at", null: false
    t.datetime "created_at", null: false
    t.index ["expires_at"], name: "index_lti_legacy_launches_on_expires_at"
    t.index ["token"], name: "index_lti_legacy_launches_on_token", unique: true
  end

  create_table "lti_line_items", id: :integer, charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.integer "lti_course_binding_id", null: false
    t.string "gradable_type", null: false
    t.integer "gradable_id"
    t.virtual "gradable_key", type: :string, as: "concat(`gradable_type`,':',ifnull(`gradable_id`,''))", stored: true
    t.string "lineitem_id", limit: 512
    t.string "label"
    t.decimal "score_maximum", precision: 10, scale: 4, default: "1.0", null: false
    t.datetime "archived_at"
    t.string "canvas_assignment_id"
    t.text "reserved_prior_state"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["lti_course_binding_id", "canvas_assignment_id"], name: "index_lti_line_items_on_binding_and_canvas_assignment", unique: true
    t.index ["lti_course_binding_id", "gradable_key"], name: "index_lti_line_items_on_binding_and_gradable_key", unique: true
    t.index ["lti_course_binding_id", "lineitem_id"], name: "index_lti_line_items_on_binding_and_lineitem", unique: true, length: { lineitem_id: 191 }
    t.index ["lti_course_binding_id"], name: "index_lti_line_items_on_lti_course_binding_id"
  end

  create_table "lti_score_signatures", id: :integer, charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.datetime "last_pushed_at", null: false
    t.bigint "lti_context_id", null: false
    t.integer "lti_line_item_id", null: false
    t.string "signature", null: false
    t.datetime "submission_reported_at"
    t.datetime "updated_at", null: false
    t.index ["lti_context_id"], name: "index_lti_score_signatures_on_lti_context_id"
    t.index ["lti_line_item_id", "lti_context_id"], name: "index_lti_score_sigs_on_li_and_ctx", unique: true
    t.index ["lti_line_item_id"], name: "index_lti_score_signatures_on_lti_line_item_id"
  end

  create_table "process_health_checks", charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.string "key", null: false
    t.string "last_outcome"
    t.datetime "last_run_at"
    t.datetime "last_succeeded_at"
    t.datetime "last_failed_at"
    t.datetime "failing_since"
    t.integer "consecutive_failures", default: 0, null: false
    t.text "last_error"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["key"], name: "index_process_health_checks_on_key", unique: true
  end

  create_table "question_group_conditionals", id: :integer, charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.integer "rapidfire_question_group_id"
    t.integer "campaign_id"
    t.datetime "created_at", precision: nil, null: false
    t.datetime "updated_at", precision: nil, null: false
    t.index ["campaign_id"], name: "index_question_group_conditionals_on_campaign_id"
    t.index ["rapidfire_question_group_id"], name: "index_question_group_conditionals_on_rapidfire_question_group_id"
  end

  create_table "rapidfire_answer_groups", id: :integer, charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.integer "question_group_id"
    t.string "user_type"
    t.integer "user_id"
    t.datetime "created_at", precision: nil
    t.datetime "updated_at", precision: nil
    t.integer "course_id"
    t.bigint "course_application_id"
    t.index ["course_application_id"], name: "index_rapidfire_answer_groups_on_course_application_id"
    t.index ["question_group_id"], name: "index_rapidfire_answer_groups_on_question_group_id"
    t.index ["user_id", "user_type"], name: "index_rapidfire_answer_groups_on_user_id_and_user_type"
  end

  create_table "rapidfire_answers", id: :integer, charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.integer "answer_group_id"
    t.integer "question_id"
    t.text "answer_text"
    t.datetime "created_at", precision: nil
    t.datetime "updated_at", precision: nil
    t.text "follow_up_answer_text"
    t.index ["answer_group_id"], name: "index_rapidfire_answers_on_answer_group_id"
    t.index ["question_id"], name: "index_rapidfire_answers_on_question_id"
  end

  create_table "rapidfire_question_groups", id: :integer, charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.string "name"
    t.datetime "created_at", precision: nil
    t.datetime "updated_at", precision: nil
    t.string "tags"
  end

  create_table "rapidfire_questions", id: :integer, charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.integer "question_group_id"
    t.string "type"
    t.text "question_text"
    t.integer "position"
    t.text "answer_options"
    t.text "validation_rules"
    t.datetime "created_at", precision: nil
    t.datetime "updated_at", precision: nil
    t.text "follow_up_question_text"
    t.text "conditionals"
    t.boolean "multiple", default: false
    t.string "course_data_type"
    t.string "placeholder_text"
    t.boolean "track_sentiment", default: false
    t.text "alert_conditions"
    t.index ["question_group_id"], name: "index_rapidfire_questions_on_question_group_id"
  end

  create_table "requested_accounts", charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.integer "course_id"
    t.string "username"
    t.string "email"
    t.datetime "created_at", precision: nil, null: false
    t.datetime "updated_at", precision: nil, null: false
  end

  create_table "retention_stats", charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.integer "course_id", null: false
    t.integer "user_id", null: false
    t.integer "sessions_during", default: 0, null: false
    t.integer "days_to_return"
    t.integer "sessions_after"
    t.integer "edits_60_90"
    t.integer "prior_edit_count", default: 0, null: false
    t.boolean "long_term_wikipedian", default: false, null: false
    t.integer "prior_course_count", default: 0, null: false
    t.datetime "computed_at", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["course_id", "user_id"], name: "index_retention_stats_on_course_id_and_user_id", unique: true
  end

  create_table "revision_ai_scores", charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.integer "revision_id"
    t.integer "wiki_id"
    t.integer "course_id"
    t.integer "user_id"
    t.integer "article_id"
    t.datetime "revision_datetime"
    t.float "avg_ai_likelihood"
    t.float "max_ai_likelihood"
    t.text "details"
    t.string "check_type"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "check_origin"
    t.integer "origin_user_id"
    t.string "url"
    t.integer "sample_id"
    t.index ["sample_id"], name: "index_revision_ai_scores_on_sample_id"
    t.index ["wiki_id", "revision_id"], name: "revision_ai_scores_by_wiki_rev"
  end

  create_table "settings", charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.string "key"
    t.text "value"
    t.datetime "created_at", precision: nil, null: false
    t.datetime "updated_at", precision: nil, null: false
    t.index ["key"], name: "index_settings_on_key", unique: true
  end

  create_table "survey_assignments", id: :integer, charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.integer "courses_user_role"
    t.datetime "created_at", precision: nil, null: false
    t.datetime "updated_at", precision: nil, null: false
    t.integer "send_date_days"
    t.integer "survey_id"
    t.boolean "send_before", default: true
    t.string "send_date_relative_to"
    t.boolean "published", default: false
    t.text "notes"
    t.integer "follow_up_days_after_first_notification"
    t.boolean "send_email"
    t.string "email_template"
    t.text "custom_email"
    t.index ["survey_id"], name: "index_survey_assignments_on_survey_id"
  end

  create_table "survey_notifications", id: :integer, charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.integer "courses_users_id"
    t.integer "course_id"
    t.integer "survey_assignment_id"
    t.boolean "dismissed", default: false
    t.datetime "email_sent_at", precision: nil
    t.datetime "created_at", precision: nil, null: false
    t.datetime "updated_at", precision: nil, null: false
    t.boolean "completed", default: false
    t.datetime "last_follow_up_sent_at", precision: nil
    t.integer "follow_up_count", default: 0
    t.index ["course_id"], name: "index_survey_notifications_on_course_id"
    t.index ["courses_users_id"], name: "index_survey_notifications_on_courses_users_id"
    t.index ["survey_assignment_id"], name: "index_survey_notifications_on_survey_assignment_id"
  end

  create_table "survey_sessions", charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.integer "survey_id", null: false
    t.integer "user_id", null: false
    t.integer "survey_notification_id"
    t.datetime "started_at", null: false
    t.datetime "completed_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["survey_id"], name: "index_survey_sessions_on_survey_id"
  end

  create_table "surveys", id: :integer, charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.string "name"
    t.datetime "created_at", precision: nil, null: false
    t.datetime "updated_at", precision: nil, null: false
    t.text "intro"
    t.text "thanks"
    t.boolean "open", default: false
    t.boolean "closed", default: false
    t.boolean "confidential_results", default: false
    t.text "optout"
  end

  create_table "surveys_question_groups", id: :integer, charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.integer "survey_id"
    t.integer "rapidfire_question_group_id"
    t.integer "position"
    t.datetime "created_at", precision: nil
    t.datetime "updated_at", precision: nil
    t.index ["rapidfire_question_group_id"], name: "index_surveys_question_groups_on_rapidfire_question_group_id"
    t.index ["survey_id"], name: "index_surveys_question_groups_on_survey_id"
  end

  create_table "system_stats", charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.date "snapshot_date", null: false
    t.bigint "total_edits", default: 0
    t.bigint "total_article_views", default: 0
    t.integer "total_articles_improved", default: 0
    t.integer "total_articles_created", default: 0
    t.integer "active_programs_count", default: 0
    t.integer "archived_programs_count", default: 0
    t.integer "new_editors_count", default: 0
    t.integer "new_editors_count_with_preregistration", default: 0
    t.integer "retained_new_editors_count", default: 0
    t.integer "active_facilitators_count", default: 0
    t.bigint "total_characters_added", default: 0
    t.text "wiki_stats"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["snapshot_date"], name: "index_system_stats_on_snapshot_date", unique: true
  end

  create_table "tags", id: :integer, charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.integer "course_id"
    t.string "tag"
    t.string "key"
    t.datetime "created_at", precision: nil
    t.datetime "updated_at", precision: nil
    t.index ["course_id", "key"], name: "index_tags_on_course_id_and_key", unique: true
  end

  create_table "ticket_dispenser_messages", charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.integer "kind", limit: 1, default: 0
    t.integer "sender_id"
    t.bigint "ticket_id"
    t.boolean "read", default: false, null: false
    t.text "content", null: false
    t.datetime "created_at", precision: nil, null: false
    t.datetime "updated_at", precision: nil, null: false
    t.text "details"
    t.index ["ticket_id"], name: "index_ticket_dispenser_messages_on_ticket_id"
  end

  create_table "ticket_dispenser_tickets", charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.bigint "project_id"
    t.integer "owner_id"
    t.integer "status", limit: 1, default: 0
    t.datetime "created_at", precision: nil, null: false
    t.datetime "updated_at", precision: nil, null: false
    t.index ["owner_id"], name: "index_ticket_dispenser_tickets_on_owner_id"
    t.index ["project_id"], name: "index_ticket_dispenser_tickets_on_project_id"
  end

  create_table "training_libraries", charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.string "name"
    t.string "wiki_page"
    t.string "slug"
    t.text "introduction"
    t.text "categories", size: :medium
    t.text "translations", size: :medium
    t.boolean "exclude_from_index", default: false
    t.datetime "created_at", precision: nil, null: false
    t.datetime "updated_at", precision: nil, null: false
    t.index ["slug"], name: "index_training_libraries_on_slug", unique: true
  end

  create_table "training_modules", charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.string "name"
    t.string "estimated_ttc"
    t.string "wiki_page"
    t.string "slug"
    t.text "slide_slugs"
    t.text "description"
    t.text "translations", size: :medium
    t.datetime "created_at", precision: nil, null: false
    t.datetime "updated_at", precision: nil, null: false
    t.integer "kind", limit: 1, default: 0
    t.text "settings"
    t.index ["slug"], name: "index_training_modules_on_slug", unique: true
  end

  create_table "training_modules_users", id: :integer, charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.integer "user_id"
    t.integer "training_module_id"
    t.string "last_slide_completed"
    t.datetime "completed_at", precision: nil
    t.datetime "created_at", precision: nil
    t.datetime "updated_at", precision: nil
    t.text "flags"
    t.index ["user_id", "training_module_id"], name: "index_training_modules_users_on_user_id_and_training_module_id", unique: true
  end

  create_table "training_slides", charset: "utf8mb4", collation: "utf8mb4_unicode_ci", options: "ENGINE=InnoDB ROW_FORMAT=DYNAMIC", force: :cascade do |t|
    t.string "title"
    t.string "title_prefix"
    t.string "summary"
    t.string "button_text"
    t.string "wiki_page"
    t.text "assessment"
    t.text "content"
    t.text "translations", size: :medium
    t.string "slug"
    t.datetime "created_at", precision: nil, null: false
    t.datetime "updated_at", precision: nil, null: false
    t.index ["slug"], name: "index_training_slides_on_slug", unique: true, length: 191
  end

  create_table "trigrams", charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.string "trigram", limit: 3
    t.integer "score", limit: 2
    t.integer "owner_id"
    t.string "owner_type"
    t.string "fuzzy_field"
    t.index ["owner_id", "owner_type", "fuzzy_field", "trigram", "score"], name: "index_for_match"
    t.index ["owner_id", "owner_type"], name: "index_by_owner"
  end

  create_table "user_profiles", id: :integer, charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.text "bio"
    t.integer "user_id"
    t.string "image_file_name"
    t.string "image_content_type"
    t.bigint "image_file_size"
    t.datetime "image_updated_at", precision: nil
    t.string "location"
    t.string "institution"
    t.text "email_preferences"
    t.string "image_file_link"
  end

  create_table "users", id: :integer, charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.string "username"
    t.datetime "created_at", precision: nil
    t.datetime "updated_at", precision: nil
    t.boolean "trained", default: false
    t.integer "global_id"
    t.datetime "remember_created_at", precision: nil
    t.string "remember_token"
    t.string "wiki_token"
    t.string "wiki_secret"
    t.integer "permissions", default: 0
    t.string "real_name"
    t.string "email"
    t.boolean "onboarded", default: false
    t.boolean "greeted", default: false
    t.boolean "greeter", default: false
    t.string "locale"
    t.string "chat_password"
    t.string "chat_id"
    t.datetime "registered_at", precision: nil
    t.datetime "first_login", precision: nil
    t.index ["username"], name: "index_users_on_username", unique: true
  end

  create_table "valid_grant_ids", charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.string "grant_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["grant_id"], name: "index_valid_grant_ids_on_grant_id", unique: true
  end

  create_table "verification_claim_assignments", charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.text "comments"
    t.datetime "completed_at"
    t.integer "course_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.integer "user_id", null: false
    t.integer "verification_claim_id", null: false
    t.index ["user_id", "course_id"], name: "index_verification_claim_assignments_on_user_id_and_course_id", unique: true
    t.index ["verification_claim_id"], name: "index_verification_claim_assignments_on_verification_claim_id"
  end

  create_table "verification_claim_responses", charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.text "answers"
    t.text "attempts"
    t.datetime "completed_at"
    t.integer "course_id", null: false
    t.datetime "created_at", null: false
    t.string "round"
    t.datetime "updated_at", null: false
    t.integer "user_id", null: false
    t.integer "verification_claim_id", null: false
    t.index ["course_id"], name: "index_verification_claim_responses_on_course_id"
    t.index ["verification_claim_id"], name: "index_verification_claim_responses_on_verification_claim_id"
    t.index ["user_id", "course_id", "verification_claim_id"], name: "index_verification_claim_responses_uniqueness", unique: true
  end

  create_table "verification_claims", charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.integer "alert_id"
    t.text "archive_url"
    t.integer "article_id"
    t.string "article_title"
    t.text "cite_text"
    t.text "context"
    t.integer "courses_users_id"
    t.datetime "created_at", null: false
    t.integer "mw_rev_id"
    t.datetime "mw_rev_timestamp"
    t.boolean "offline_source"
    t.string "ref_id"
    t.text "sentence", null: false
    t.integer "source_course_id"
    t.text "source_url"
    t.string "subject"
    t.datetime "updated_at", null: false
    t.integer "wiki_id", null: false
    t.index ["alert_id"], name: "index_verification_claims_on_alert_id"
    t.index ["courses_users_id"], name: "index_verification_claims_on_courses_users_id"
    t.index ["source_course_id"], name: "index_verification_claims_on_source_course_id"
    t.index ["subject"], name: "index_verification_claims_on_subject"
    t.index ["wiki_id", "mw_rev_id"], name: "index_verification_claims_on_wiki_id_and_mw_rev_id"
  end

  create_table "versions", id: :integer, charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.string "item_type", null: false
    t.integer "item_id", null: false
    t.string "event", null: false
    t.string "whodunnit"
    t.text "object", size: :long
    t.datetime "created_at", precision: nil
    t.index ["item_type", "item_id"], name: "index_versions_on_item_type_and_item_id"
  end

  create_table "weeks", id: :integer, charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.string "title"
    t.integer "course_id"
    t.datetime "created_at", precision: nil
    t.datetime "updated_at", precision: nil
    t.integer "order", default: 1, null: false
    t.index ["course_id"], name: "index_weeks_on_course_id"
  end

  create_table "wikis", id: :integer, charset: "utf8mb4", collation: "utf8mb4_unicode_ci", force: :cascade do |t|
    t.string "language", limit: 16
    t.string "project", limit: 16
    t.index ["language", "project"], name: "index_wikis_on_language_and_project", unique: true
  end

  add_foreign_key "admin_course_notes", "courses", column: "courses_id"
  add_foreign_key "course_application_forms", "courses", on_delete: :cascade
  add_foreign_key "course_stats", "courses"
  add_foreign_key "course_wiki_namespaces", "courses_wikis", column: "courses_wikis_id", on_delete: :cascade
  add_foreign_key "facilitator_stats", "users"
  add_foreign_key "lti_consumer_keys", "courses", on_delete: :cascade
  add_foreign_key "lti_contexts", "lti_course_bindings", on_delete: :cascade
  add_foreign_key "lti_contexts", "users", on_delete: :cascade
  add_foreign_key "lti_course_bindings", "courses", on_delete: :cascade
  add_foreign_key "lti_line_items", "lti_course_bindings", on_delete: :cascade
  add_foreign_key "lti_score_signatures", "lti_contexts", on_delete: :cascade
  add_foreign_key "lti_score_signatures", "lti_line_items", on_delete: :cascade
end
