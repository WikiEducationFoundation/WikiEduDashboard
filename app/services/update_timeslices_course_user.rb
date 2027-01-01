# frozen_string_literal: true

require_dependency "#{Rails.root}/lib/timeslice_cleaner"
require_dependency "#{Rails.root}/lib/timeslice_manager"
require_dependency "#{Rails.root}/lib/articles_courses_cleaner"
require_dependency "#{Rails.root}/lib/revision_data_manager"
require_dependency "#{Rails.root}/lib/course_revision_updater"
require_dependency "#{Rails.root}/lib/replica"

class UpdateTimeslicesCourseUser
  def initialize(course, update_service: nil)
    @course = course
    @timeslice_cleaner = TimesliceCleaner.new(course)
    @timeslice_manager = TimesliceManager.new(course)
    @update_service = update_service
  end

  def run
    # If this is the first course update, then we don't need to update course user timeslices
    return unless @course.was_course_ever_updated?
    # Get the existing students in the course (we don't create timeslices for non-students)
    current_user_ids = @course.students.pluck(:id)

    # Users for whose exist a course user timeslice are considered processed
    processed_users = CourseUserWikiTimeslice.where(course: @course)
                                             .select(:user_id).distinct.pluck(:user_id)

    deleted_user_ids = processed_users - current_user_ids
    remove_courses_users(deleted_user_ids)

    # Users that were added after the last course update start are considered new
    # It's not safe to rely on new_user_ids = current_user_ids - processed_users
    @course_update_start = @course.last_update_start_time
    new_user_ids = @course.students.where('courses_users.created_at >= ?',
                                          @course_update_start).pluck(:id)
    add_user_ids(new_user_ids)
  end

  private

  def add_user_ids(user_ids)
    return if user_ids.empty?

    Rails.logger.info "UpdateTimeslicesCourseUser: Course: #{@course.slug}\
    Adding new users: #{user_ids}"

    add_user_ids_acuwt(user_ids)
  end

  # Update created_at field for courses users to prevent re-marking them as newly added
  def update_created_at_for_users(user_ids)
    @course.courses_users.where(user_id: user_ids)
           .update_all(created_at: @course_update_start - 1.second) # rubocop:disable Rails/SkipsModelValidations
  end

  # Process new users one at a time, marking each as no-longer-new as soon as all their
  # revisions were processed, so that an interrupted update doesn't redo completed users.
  # If processing fails for some wiki, the user is kept new (all their wikis are retried
  # next update), so we skip their remaining wikis instead of doing work that would be
  # redone anyway. A Replica failure instead stops the whole update (see UpdateCourseStats).
  def add_user_ids_acuwt(user_ids)
    user_ids.each do |user_id|
      user = User.find(user_id)
      failed = false
      @course.wikis.each do |wiki|
        fetch_and_create_acuwt_for_new_user(wiki, user)
      rescue Replica::RequestFailedError
        # Don't move on to the next user; stop the whole update (see UpdateCourseStats).
        raise
      rescue StandardError => e
        failed = true
        log_user_processing_error(e, user_id, wiki.id)
        keep_user_new(user_id)
        break
      end
      update_created_at_for_users([user_id]) unless failed
    end
  end

  # Move created_at past this update's start, so the user is still new for the next
  # update once this one is logged.
  def keep_user_new(user_id)
    @course.courses_users.where(user_id:)
           .update_all(created_at: Time.zone.now) # rubocop:disable Rails/SkipsModelValidations
  end

  # Fetch the new user's revisions one course wiki timeslice at a time, so that a single
  # fetch/processing pass is never bigger than what the timeslice splitting already
  # determined this course can handle.
  def fetch_and_create_acuwt_for_new_user(wiki, user)
    updater = CourseRevisionUpdater.new(@course, update_service: @update_service)
    timeslices_to_process(wiki).each do |cwt|
      revisions = updater.fetch_revisions_for_new_users(
        wiki, [user], cwt.start, cwt.end
      )
      next if revisions.empty?

      create_acuwt_records_for_timeslice(wiki, cwt, revisions)
      CourseWikiTimeslice.where(id: cwt.id)
                         .update_all(needs_reaggregation: true) # rubocop:disable Rails/SkipsModelValidations
    end
  end

  # Every timeslice up to the current ingestion limit. Future timeslices can't
  # contain revisions yet, so fetching them would be wasted requests.
  def timeslices_to_process(wiki)
    timeslices = CourseWikiTimeslice.for_course_and_wiki(@course, wiki)
    latest_start = @timeslice_manager.get_latest_start_time_for_wiki(wiki)
    latest_start ? timeslices.where('start <= ?', latest_start) : timeslices
  end

  def log_user_processing_error(error, user_id, wiki_id)
    Sentry.capture_message "#{@course.slug} new user processing error: #{error}",
                           level: 'error',
                           extra: { course_id: @course.id, user_id:, wiki_id: }
  end

  def create_acuwt_records_for_timeslice(wiki, cwt, revisions)
    ArticleCourseUserWikiTimeslice.bulk_upsert_from_revisions(
      @course, wiki, cwt.start, cwt.end, revisions
    )
  end

  def remove_courses_users(user_ids)
    return if user_ids.empty?

    Rails.logger.info "UpdateTimeslicesCourseUser: Course: #{@course.slug}\
    Removing old users: #{user_ids}"

    remove_courses_users_acuwt(user_ids)
  end

  def remove_courses_users_acuwt(user_ids)
    acuwt_records = ArticleCourseUserWikiTimeslice.where(course: @course, user_id: user_ids)
    # Marks CWT as needs_reaggregation; deletes ACT and CUWT rows for affected periods
    @timeslice_cleaner.reset_timeslices_for_reaggregation_from_acuwt(acuwt_records)
    # Delete ACUWT records for removed users
    @timeslice_cleaner.delete_acuwt_for_deleted_course_users(user_ids)
    # Delete articles courses that were updated only for removed users
    ArticlesCoursesCleaner.clean_articles_courses_for_user_ids(@course, user_ids)
  end
end
