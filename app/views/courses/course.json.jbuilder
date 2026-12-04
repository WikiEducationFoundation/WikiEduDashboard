# frozen_string_literal: true

json.course do
  user_role = viewer_role(@course)

  json.call(@course, :id, :title, :description, :start, :end, :school,
            :subject, :slug, :url, :submitted, :expected_students, :timeline_start,
            :timeline_end, :day_exceptions, :weekdays, :no_day_exceptions,
            :updated_at, :string_prefix, :use_start_and_end_times, :type,
            :home_wiki, :character_sum,  :upload_count, :uploads_in_use_count,
            :upload_usages_count, :cloned_status, :flags, :level, :format, :private,
            :closed?, :training_library_slug, :peer_review_count, :needs_update,
            :update_until, :withdrawn, :created_at, :grant_id)

  json.confidential @course.confidential?
  # Privacy mode: the real title and institution are admin-only. Everyone else
  # gets the obfuscated values already stored on the course.
  if @course.confidential? && current_user&.admin?
    detail = @course.confidential_course_detail
    json.real_title detail.real_title
    json.real_school detail.real_school
  end

  json.wikis @course.wikis, :language, :project
  json.namespaces format_wiki_namespaces(@course.course_wiki_namespaces)
  json.timeline_enabled @course.timeline_enabled?
  json.disable_student_emails @course.disable_student_emails?
  json.academic_system @course.academic_system
  json.home_wiki_bytes_per_word @course.home_wiki.bytes_per_word
  json.home_wiki_edits_enabled @course.home_wiki.edits_enabled?
  json.wiki_edits_enabled @course.wiki_edits_enabled?
  json.assignment_edits_enabled @course.assignment_edits_enabled?
  json.wiki_course_page_enabled @course.wiki_course_page_enabled?
  json.enrollment_edits_enabled @course.enrollment_edits_enabled?
  json.account_requests_enabled @course.account_requests_enabled?
  json.online_volunteers_enabled @course.online_volunteers_enabled?
  json.progress_tracker_enabled @course.progress_tracker_enabled?
  json.assignments_tab_enabled @course.assignments_tab_enabled?
  json.stay_in_sandbox @course.stay_in_sandbox?
  json.no_sandboxes @course.no_sandboxes?
  json.retain_available_articles @course.retain_available_articles?
  json.review_bibliography @course.review_bibliography?
  json.article_scoped @course.article_scoped_enabled?
  json.term @course.cloned_status == 1 ? '' : @course.term
  json.legacy @course.legacy?
  json.ended @course.end < Time.zone.now
  json.published CampaignsCourses.exists?(course_id: @course.id)
  json.closed @course.closed?
  json.enroll_url "#{request.base_url}#{course_slug_path(@course.slug)}/enroll/"
  json.wiki_string_prefix @course.home_wiki.string_prefix
  json.returning_instructor @course.returning_instructor?
  json.eligible_for_active_research_experiment @course.eligible_for_active_research_experiment?
  json.research_experiment_open_to_students @course.research_experiment_open_to_students?
  json.metadata_locked @course.metadata_locked?

  # The stored edit counts are CSV data, not overview stats.
  displayed_stats = @course&.course_stat&.stats_hash
                           &.except(*StoreTimesliceEditCounts::STATS_HASH_KEYS)
  if displayed_stats.present?
    formatted_stats = format_course_stats(displayed_stats)
    json.course_stats do
      json.id @course.course_stat.id
      json.stats_hash formatted_stats
    end
  end

  json.created_count number_to_human @course.new_article_count
  json.edited_count number_to_human @course.article_count
  json.article_count @course.article_count
  json.edit_count number_to_human @course.revision_count
  json.student_count @course.user_count
  json.trained_count @course.trained_count
  json.word_count number_to_human @course.word_count
  json.references_count number_to_human @course.references_count
  json.view_count number_to_human @course.view_sum
  json.character_sum_human number_to_human @course.character_sum
  json.syllabus @course.syllabus.url if @course.syllabus.file?
  json.updates average_delay: @course.flags['average_update_delay'],
               last_update: @course.flags['update_logs']&.values&.last

  # For the application card on the apply link (Scholars & Scientists courses,
  # Wiki Education Dashboard only). See CourseApplicationsController.
  if Features.wiki_ed? && @course.applications_allowed?
    application_form = @course.course_application_form
    json.application do
      json.has_form application_form.present?
      json.open application_form&.accepting_applications? || false
      json.applied current_user.present? &&
                   @course.course_applications.exists?(user: current_user)
      json.intro_html simple_format(application_form.intro) if application_form&.intro.present?
      json.form_url "/courses/#{@course.slug}/apply/form"
      # For the Admin box: all applications, and those still awaiting a decision.
      if current_user&.admin?
        json.total_count @course.course_applications.count
        json.submitted_count @course.course_applications.submitted.count
      end
    end
  end

  if [CoursesUsers::Roles::STUDENT_ROLE, CoursesUsers::Roles::INSTRUCTOR_ROLE].include? user_role
    json.incomplete_assigned_modules @course.training_progress_manager
                                            .incomplete_assigned_modules(current_user)
  end

  if current_user&.admin?
    json.missing_expected_modules FindMissingExpectedModules.new(@course).missing_module_names
  end

  if user_role >= 0 # user enrolled in course
    json.survey_notifications(current_user.survey_notifications.active) do |notification|
      if notification.course.id == @course.id
        json.id notification.id
        json.survey_url course_survey_url(notification).to_s
        json.message notification.survey_assignment.custom_banner_message
      end
    end
  end

  if user_role.positive? # non-student role
    json.passcode_required @course.passcode_required?
    json.passcode @course.passcode
    json.canUploadSyllabus true
    json.requestedAccounts @course.requested_accounts.count if @course.account_requests_enabled?
  elsif @course.passcode
    # If there is a passcode, send a placeholder value. If not, send empty string.
    json.passcode @course.passcode.blank? ? '' : '****'
    json.canUploadSyllabus false
  end
end
