# frozen_string_literal: true

require 'oauth'
require_dependency "#{Rails.root}/lib/wiki_edits"
require_dependency "#{Rails.root}/lib/lift_wing_api"
require_dependency "#{Rails.root}/lib/list_course_manager"
require_dependency "#{Rails.root}/lib/tag_manager"
require_dependency "#{Rails.root}/lib/course_creation_manager"
require_dependency "#{Rails.root}/app/workers/update_course_worker"
require_dependency "#{Rails.root}/app/workers/notify_untrained_users_worker"
require_dependency "#{Rails.root}/app/workers/announce_course_worker"
require_dependency "#{Rails.root}/lib/alerts/check_timeline_alert_manager"
require_dependency "#{Rails.root}/lib/errors/rescue_errors"
require_dependency "#{Rails.root}/lib/grant_id_list"

#= Controller for course functionality
class CoursesController < ApplicationController
  include CourseHelper
  include Errors::RescueErrors

  respond_to :html, :json
  before_action :require_permissions, only: %i[notify_untrained
                                               delete_all_weeks]
  before_action :require_admin_permissions, only: [:tag]
  before_action :require_campaign_list_permissions, only: [:list]
  before_action :restrict_course_fields, only: %i[create update]

  ################
  # CRUD methods #
  ################

  def create
    require_signed_in

    course_creation_manager = CourseCreationManager.new(course_params, wiki_params,
                                                        courses_wikis_params,
                                                        params[:course][:scoping_methods],
                                                        initial_campaign_params,
                                                        instructor_role_description, current_user,
                                                        params[:course][:ta_support],
                                                        confidential: confidential_param?)
    unless course_creation_manager.valid?
      render json: { message: course_creation_manager.invalid_reason },
             status: :not_found
      return
    end
    @course = course_creation_manager.create
    # return early if the course was not persisted to the db
    return if @course.id.nil?
    handle_post_course_creation_updates
  end

  def update
    validate
    slug_from_params if should_set_slug?
    reject_disallowed_rename { return }
    reject_invalid_grant_id { return }
    handle_course_announcement(@course.instructors.first)
    @course.update update_params
    update_courses_wikis
    update_course_wiki_namespaces
    update_flags
    ensure_passcode_set
    UpdateCourseWorker.schedule_edits(course: @course, editing_user: current_user)
    render json: { course: @course }
  rescue Wiki::InvalidWikiError => e
    message = I18n.t('courses.error.invalid_wiki', domain: e.domain)
    render json: { errors: e, message: },
           status: :not_found
  end

  def destroy
    validate
    require_admin_to_delete_published_course
    reject_deletion_of_event_synced_course { return }
    DeleteCourseWorker.schedule_deletion(course: @course, current_user:)
    render json: { success: true }
  end

  # /courses/school/title_(term)
  # /courses/school/title_(term)/subpage
  def show
    @course = find_course_by_slug("#{params[:school]}/#{params[:titleterm]}")
    protect_privacy
    verify_edit_credentials { return }
    set_enrollment_details_in_session

    # Only responds to HTML, so spiders fetching index.php will get a 404.
    respond_to do |format|
      format.html { render }
    end
  end

  def find
    course = Course.find(params[:course_id])
    require_course_visible(course)
    redirect_to "/courses/#{course.slug}"
  end

  def search
    search_presenter = CoursesPresenter.new(
      current_user:,
      courses_list: Course.where(private: false)
    )
    @query = params[:search]
    @courses = search_presenter.search_courses(@query)
  end

  ##############################
  # Course data json endpoints #
  ##############################

  # /courses/school/title_(term)/course.json
  def course
    set_course
    verify_edit_credentials { return }
  end

  def articles
    set_course
    set_limit
    set_after_article_id
    set_user_id
  end

  def users
    set_course
  end

  def assignments
    set_course
  end

  def campaigns
    set_course
  end

  def categories
    set_course
  end

  def tags
    set_course
  end

  def timeline
    set_course
  end

  def uploads
    set_course
  end

  def alerts
    set_course
    @alerts = current_user&.admin? ? @course.alerts : @course.public_alerts
  end

  def classroom_program_students_json
    courses = Course.classroom_program_students
    render json: courses.as_json(
      only: %i[title school slug],
      include: {
        students: {
          only: %i[username]
        }
      }
    )
  end

  def classroom_program_students_and_instructors_json
    courses = Course.classroom_program_students_and_instructors
    render json: courses.as_json(
      only: %i[title school slug],
      include: {
        students: {
          only: %i[username]
        },
        instructors: {
          only: %i[username]
        }
      }
    )
  end

  def fellows_cohort_students_json
    courses = Course.fellows_cohort_students
    render json: courses.as_json(
      only: %i[title school slug],
      include: {
        students: {
          only: %i[username]
        }
      }
    )
  end

  def fellows_cohort_students_and_instructors_json
    courses = Course.fellows_cohort_students_and_instructors
    render json: courses.as_json(
      only: %i[title school slug],
      include: {
        students: {
          only: %i[username]
        },
        instructors: {
          only: %i[username]
        }
      }
    )
  end

  ##########################
  # User-initiated actions #
  ##########################

  def check
    course_exists = Course.exists?(slug: params[:id])
    render json: { course_exists: }
  end

  # JSON method for listing/unlisting course
  def list
    @course = find_course_by_slug(params[:id])
    campaign = Campaign.find_by(title: campaign_params[:title])
    unless campaign
      render json: {
        message: "Sorry, #{campaign_params[:title]} is not a valid campaign."
      }, status: :not_found
      return
    end
    method = request.request_method.downcase

    manager = ListCourseManager.new(@course, campaign)
    case method
    when 'post'
      manager.handle_post
    when 'delete'
      manager.handle_delete
    end
  end

  def tag
    @course = find_course_by_slug(params[:id])
    TagManager.new(@course).manage(request)
  end

  def manual_update
    require_super_admin_permissions
    @course = find_course_by_slug(params[:id])
    # This is not completely safe, as there is always the possibility that the backup
    # starts right after this check. However, it is an easy way to avoid running a
    # manual update when we already know a backup is waiting or running.
    if Backup.current_backup
      return render json: { message: 'not_ready' }, status: :service_unavailable
    end
    UpdateCourseStats.new(@course)
    redirect_to "/courses/#{@course.slug}"
  end

  def needs_update
    @course = find_course_by_slug(params[:id])
    require_update_permission
    # A full update rebuilds the course's timeslices, so it also moves legacy courses to ACUWT.
    @course.flags[:use_acuwt] = true
    @course.update(needs_update: true)
    render json: { result: I18n.t('courses.creator.update_scheduled') },
           status: :ok
  end

  def notify_untrained
    @course = find_course_by_slug(params[:id])
    NotifyUntrainedUsersWorker.schedule_notifications(course: @course, notifying_user: current_user)
    render plain: '', status: :ok
  end
  helper_method :notify_untrained

  def delete_all_weeks
    @course = find_course_by_slug(params[:id])
    @course.weeks.destroy_all
    CheckTimelineAlertManager.new(@course)
    render plain: '', status: :ok
  end

  ##################
  # Helper methods #
  ##################

  private

  def set_course
    @course = find_course_by_slug(params[:slug])
    protect_privacy
  end

  def campaign_params
    params.require(:campaign).permit(:title)
  end

  # On Wiki Ed, a course in a campaign has been approved, and the course page
  # offers deletion to non-admins only before that (available_actions.jsx).
  def require_admin_to_delete_published_course
    return unless Features.wiki_ed? && @course.campaigns.any?
    return if current_user&.admin?
    raise NotPermittedError
  end

  # As on the course page: participants and editors of an ended course, and
  # admins of any course, can schedule a full update.
  def require_update_permission
    require_signed_in
    return if current_user.admin?
    participant = current_user.nonvisitor?(@course) || current_user.can_edit?(@course)
    raise NotPermittedError unless participant && @course.end < Time.zone.now
  end

  # Adding a course to a campaign approves it on Wiki Ed, which only admins
  # may do. On P&E, course editors manage their own course's campaigns.
  def require_campaign_list_permissions
    return require_admin_permissions if Features.wiki_ed?
    require_permissions
  end

  # Signed-out requests get no further: create requires sign-in and update
  # requires edit rights.
  def restrict_course_fields
    return unless current_user && params[:course].is_a?(ActionController::Parameters)
    course = Course.find_by(slug: params[:id].gsub(/\.json$/, '')) if action_name == 'update'
    RestrictCourseParams.new(course_params: params[:course], user: current_user, course:)
  end

  def validate
    slug = params[:id].gsub(/\.json$/, '')
    @course = find_course_by_slug(slug)
    raise NotPermittedError unless current_user&.can_edit?(@course) || copier_finishing_copy?
  end

  # CopyCourseController doesn't enroll the user who copies a course, so that
  # user may edit the copy until its setup modal is finished.
  def copier_finishing_copy?
    return false unless current_user && @course.cloned_status == 3
    @course.flags[:copied_by_user_id] == current_user.id
  end

  def handle_course_announcement(instructor)
    # Only send submission emails at submission time.
    # Instructor userpage templates are now posted when the course is approved
    # (via ListCourseManager) instead of at submission time.
    return unless Features.wiki_ed?
    newly_submitted = !@course.submitted? && course_params[:submitted] == true
    return unless newly_submitted
    # Needs to be switched to submitted before the announcement edits are made
    @course.update(submitted: true)
    AddSubmittedTag.new(@course)
    CourseSubmissionMailerWorker.schedule_email(@course, instructor) if instructor
    AnnounceCourseWorker.schedule_announcement(course: @course,
                                               editing_user: current_user,
                                               instructor:) if instructor
  end

  # A privacy-mode course reaches this only with its stored title and school
  # (see #reject_rename_of_confidential_course), so its slug is rebuilt from the
  # obfuscated stand-ins and can still follow a new term, as a clone's must.
  def should_set_slug?
    %i[title school].all? { |key| params[:course].key?(key) }
  end

  # Privacy mode is a Wiki Ed feature: the P&E Dashboard has no admin workflow
  # for the real values, and the obfuscated stand-ins are English.
  def confidential_param?
    return false unless Features.wiki_ed?
    ActiveRecord::Type::Boolean.new.cast(params[:course][:confidential]).present?
  end

  # Each guard renders and then yields to the caller's block, which returns from
  # the action, so at most one of them renders.
  def reject_disallowed_rename(&)
    reject_rename_of_confidential_course(&)
    reject_rename_of_event_synced_course(&)
  end

  # The obfuscated title and school of a privacy-mode course are what keep it
  # anonymous, so editing them would deanonymize the course. Admins change the
  # real values through ConfidentialCourseDetailsController instead.
  def reject_rename_of_confidential_course
    return unless @course.confidential?
    return unless renaming?(:title) || renaming?(:school)
    render json: { message: I18n.t('courses.error.confidential_rename') }, status: :conflict
    yield
  end

  def renaming?(key)
    params[:course].key?(key) && params[:course][key] != @course.send(key)
  end

  def slug_from_params(course = params[:course])
    slug = +"#{course[:school]}/#{course[:title]}"
    slug << "_(#{course[:term]})" if course[:term].present?

    course[:slug] = slug.tr(' ', '_')
  end

  # Courses linked to a Wikimedia Event Registration event are looked up by slug
  # by the CampaignEvents extension, which has no way to learn that the course
  # went away. Deleting or renaming one silently breaks registration for that
  # event (see https://phabricator.wikimedia.org/T437639), so refuse until the
  # organizer unlinks the event first.
  def reject_deletion_of_event_synced_course
    return unless @course.controlled_by_event_center?
    render json: { message: I18n.t('courses.error.event_sync_delete') }, status: :conflict
    yield
  end

  def reject_rename_of_event_synced_course
    return unless @course.controlled_by_event_center?
    return unless params[:course][:slug].present? && params[:course][:slug] != @course.slug
    render json: { message: I18n.t('courses.error.event_sync_rename') }, status: :conflict
    yield
  end

  # A new grant ID must be on the grant ID spreadsheet. The course's current ID
  # is not checked again, because the client sends it back with every save,
  # and a course can always clear its grant ID.
  def reject_invalid_grant_id
    return unless course_params.key?(:grant_id)
    grant_id = normalized_grant_id
    return if grant_id.nil? || grant_id == @course.grant_id
    message = grant_id_error(grant_id)
    return unless message
    render json: { message:, field: 'grant_id' }, status: :unprocessable_content
    yield
  end

  def grant_id_error(grant_id)
    return I18n.t('courses.error.grant_ids_unavailable') unless GrantIdList.available?
    return if GrantIdList.include?(grant_id)
    I18n.t('courses.error.invalid_grant_id', grant_id:)
  end

  # The grant ID list holds only the numbers and dashes, so the G- prefix
  # that grant IDs are usually written with is dropped.
  def normalized_grant_id
    course_params[:grant_id].to_s.strip.sub(/\Ag-\s*/i, '').presence
  end

  def ensure_passcode_set
    return unless course_params[:passcode].nil?
    @course.update(passcode: GeneratePasscode.call)
  end

  def initial_campaign_params
    params
      .require(:course)
      .permit(:initial_campaign_id, :template_description)
  end

  def wiki_params
    params
      .require(:course)
      .fetch(:home_wiki, {})
      .permit(:language, :project)
  end

  def courses_wikis_params
    params
      .require(:course)
      .permit(wikis: [:language, :project])
  end

  def update_courses_wikis
    multi_wikis = courses_wikis_params[:wikis]
    return if multi_wikis.nil?
    new_wikis = multi_wikis.map do |wiki|
      Wiki.get_or_create(language: wiki[:language], project: wiki[:project])
    end
    @course.update_wikis(new_wikis)
  end

  def course_wiki_namespaces_params
    params.require(:course).permit(namespaces: [])[:namespaces]
  end

  def update_course_wiki_namespaces
    namespaces = course_wiki_namespaces_params || []
    # Each entry in namespaces uses wiki domain and namespace
    # Eg.: for cookbook, its "en.wikibooks.org-namespace-102"
    @course.courses_wikis.each do |course_wiki|
      # Match on the whole prefix, as wiki domains can contain hyphens (eg. cbk-zam)
      key_prefix = "#{course_wiki.wiki.domain}-namespace-"
      course_wiki_namespaces = []
      namespaces.each do |ns|
        next unless ns.start_with?(key_prefix)
        ns_id = ns.delete_prefix(key_prefix).to_i
        cw_ns = course_wiki.course_wiki_namespaces.find_or_create_by(namespace: ns_id)
        course_wiki_namespaces << cw_ns
      end
      course_wiki.update_namespaces(course_wiki_namespaces)
    end
  end

  def update_flags
    update_boolean_flags
    update_edit_settings
    update_academic_system
    update_course_format
    update_last_reviewed
    update_assignment_settings
    @course.save
  end

  UPDATABLE_FLAGS = [
    :timeline_enabled,
    :wiki_edits_enabled,
    :online_volunteers_enabled,
    :disable_student_emails,
    :stay_in_sandbox,
    :no_sandboxes,
    :retain_available_articles,
    :declined
  ].freeze
  def update_boolean_flags
    UPDATABLE_FLAGS.each do |flag|
      case params.dig(:course, flag)
      when true
        @course.flags[flag] = true
      when false
        @course.flags[flag] = false
      end
    end
  end

  def update_edit_settings
    # Absent for users who may not change them; see RestrictCourseParams.
    return unless Course::EDIT_SETTING_KEYS.any? { |key| params[:course].key?(key) }
    update_flags = {}
    Course::EDIT_SETTING_KEYS.each do |key|
      update_flags[key] = params.dig(:course, key)
    end
    @course.flags['edit_settings'] = update_flags
  end

  def update_academic_system
    @course.flags['academic_system'] = params.dig(:course, 'academic_system')
  end

  def update_course_format
    @course.flags['format'] = params.dig(:course, 'format')
  end

  def update_timeslice_duration
    # Set the default timeslice_duration to the default value
    @course.flags[:timeslice_duration] = { default: TimesliceManager::TIMESLICE_DURATION }
  end

  # New courses use the ACUWT update path; existing courses are migrated separately.
  def update_use_acuwt
    @course.flags[:use_acuwt] = true
  end

  def update_last_reviewed
    username = params.dig(:course, 'last_reviewed', 'username')
    timestamp = params.dig(:course, 'last_reviewed', 'timestamp')
    return unless username && timestamp
    @course.flags['last_reviewed'] = {
      'username' => username,
      'timestamp' => timestamp
    }
  end

  def update_assignment_settings
    max_group_size = params.dig(:course, :flags, :max_group_size)

    @course.flags[:max_group_size] = max_group_size.to_i if max_group_size.present?
  end

  def handle_post_course_creation_updates
    update_courses_wikis
    update_course_wiki_namespaces
    update_academic_system
    update_course_format
    update_timeslice_duration
    update_use_acuwt
    @course.save
  end

  def course_params
    params
      .require(:course)
      .permit(:id, :title, :description, :school, :term, :slug, :subject,
              :expected_students, :start, :end, :submitted, :passcode,
              :timeline_start, :timeline_end, :day_exceptions, :weekdays,
              :no_day_exceptions, :cloned_status, :type, :level, :private, :withdrawn,
              :grant_id)
  end

  def update_params
    course_attributes = course_params.to_h

    if params[:course].key?(:home_wiki)
      home_wiki = Wiki.get_or_create language: params.dig(:course, :home_wiki, :language),
                                     project: params.dig(:course, :home_wiki, :project)
      course_attributes[:home_wiki_id] = home_wiki[:id]
    end

    course_attributes.delete(:passcode) if params[:course][:passcode] == '****'
    course_attributes[:grant_id] = normalized_grant_id if course_attributes.key?(:grant_id)

    course_attributes
  end

  def instructor_role_description
    params.require(:course).permit(:role_description)[:role_description]
  end

  # How many articles articles.json returns. The frontend asks for 500 and
  # adds 500 each time the user wants more; a request without a limit used
  # to load every article of the course, which is enough to exhaust a web
  # worker's memory on a large course.
  DEFAULT_ARTICLES_LIMIT = 500
  MAX_ARTICLES_LIMIT = 5000
  def set_limit
    limit = params[:limit].to_i
    limit = DEFAULT_ARTICLES_LIMIT unless limit.positive?
    @limit = [limit, MAX_ARTICLES_LIMIT].min
  end

  # Cursor for paging through articles.json: only articles with an id greater
  # than this are returned. A missing or invalid value means the first page.
  # This replaced an after_id cursor on articles_courses.id; the new name means a
  # client still sending that old cursor gets the first page again instead of
  # skipping articles.
  def set_after_article_id
    after_article_id = params[:after_article_id].to_i
    @after_article_id = after_article_id if after_article_id.positive?
  end

  # Optional filter for articles.json: only articles_courses that this user edited.
  # A missing or invalid value means no filter.
  def set_user_id
    user_id = params[:user_id].to_i
    @user_id = user_id if user_id.positive?
  end

  # If the user could make an edit to the course, this verifies that
  # their tokens are working. If their credentials are found to be invalid,
  # they get logged out immediately, and this method redirects them to the home
  # page, so that they don't make edits that fail upon save.
  # We don't need to do this too often, though.
  # rubocop:disable Metrics/CyclomaticComplexity
  def verify_edit_credentials
    return if Features.disable_wiki_output?
    return unless @course.home_wiki.edits_enabled?
    return unless current_user&.can_edit?(@course)
    return if current_user.wiki_token && current_user.updated_at > 12.hours.ago
    return if WikiEdits.new(@course.home_wiki).oauth_credentials_valid?(current_user)
    redirect_to root_path
    yield
  end
  # rubocop:enable Metrics/CyclomaticComplexity

  def protect_privacy
    require_course_visible(@course)
  end

  # If this is an enroll link, save the slug and enroll code
  # in the session so that it can be used upon successful
  # oauth login.
  # The session data will be used in
  # OmniauthCallbacksController.
  def set_enrollment_details_in_session
    return unless params.key? 'enroll'
    session['course_slug'] = @course.slug
    session['enroll_code'] = params['enroll'] || ''
  end
end
