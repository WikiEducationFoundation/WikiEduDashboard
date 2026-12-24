# frozen_string_literal: true

require_dependency "#{Rails.root}/lib/course_revision_updater"
require_dependency "#{Rails.root}/lib/article_status_manager"
require_dependency "#{Rails.root}/lib/article_namespaces_manager"
require_dependency "#{Rails.root}/lib/importers/course_upload_importer"
require_dependency "#{Rails.root}/lib/data_cycle/update_logger"
require_dependency "#{Rails.root}/lib/analytics/histogram_plotter"
require_dependency "#{Rails.root}/lib/importers/revision_score_importer"
require_dependency "#{Rails.root}/lib/importers/average_views_importer"
require_dependency "#{Rails.root}/lib/course_cache_manager"
require_dependency "#{Rails.root}/lib/errors/update_service_error_helper"
require_dependency "#{Rails.root}/lib/data_cycle/course_queue_sorting"
require_dependency "#{Rails.root}/lib/data_cycle/update_debugger"
require_dependency "#{Rails.root}/lib/replica"
require_dependency "#{Rails.root}/app/services/update_course_wiki_timeslices"

#= Updates stats for a specific course. This includes importing data (revisions, uploads,
# Wikidata stats, categories, article views), processing it (mostly through timeslices
# records), and updating cached stats.
class UpdateCourseStats
  include UpdateServiceErrorHelper
  include CourseQueueSorting

  def initialize(course, sidekiq_status_logger: nil)
    sidekiq_status_logger.pause_until_no_backup unless sidekiq_status_logger.nil?
    @course = course
    # If the upate was explicitly requested by a user,
    # it could be because the dates or other paramters were just changed.
    # In that case, do a full update rather than just fetching the most
    # recent revisions.
    @full_update = @course.needs_update
    @debugger = UpdateDebugger.new(@course)

    @start_time = Time.zone.now.to_datetime
    UpdateLogger.update_course_with_unfinished_update(@course, 'start_time' => @start_time)
    perform_update
  end

  private

  # Any step can hit a Replica failure, so stop the whole update and report once.
  def perform_update
    import_uploads
    update_categories
    update_articles
    @processed, @reprocessed, @reaggregated = UpdateCourseWikiTimeslices.new(@course, @debugger,
                                                                             update_service: self)
                                                                        .run(all_time: @full_update)
    update_caches
    # Average views are calculated from ArticlesCourses#first_revision, which
    # update_caches sets for new records, so this has to run after it.
    update_average_pageviews
    update_wikidata_stats if wikidata
    # This needs to happen after `update_caches` because it relies on ArticlesCourses#new_article
    # to calculate new article stats for each namespace.
    update_wiki_namespace_stats
    log_end_of_update
    reset_purge_state
  rescue Replica::RequestFailedError => e
    report_replica_failure(e)
  end

  # The stopped update is left as unfinished (not logged in update_logs), so the
  # next update's cutoffs still point at the last complete update.
  def report_replica_failure(error)
    kind = error.is_a?(Replica::RateLimitedError) ? 'rate-limited' : 'request-failed'
    Sentry.capture_message(
      "Replica #{kind}: update stopped for #{@course.slug}",
      level: 'warning',
      fingerprint: ["replica-#{kind}"],
      tags: sentry_tags.merge(http_status: error.status),
      extra: { retry_after_seconds: error.retry_after_seconds,
               response_body: error.response_body.to_s.first(500) }
    )
  end

  def import_uploads
    @debugger.log_update_progress :start
    CourseUploadImporter.new(@course, update_service: self).run
    @debugger.log_update_progress :uploads_imported
  end

  def update_categories
    Category.refresh_categories_for(@course, update_service: self)
    @debugger.log_update_progress :categories_updated
  end

  def update_article_status
    ArticleStatusManager.update_article_status_for_course(@course, update_service: self)
    @debugger.log_update_progress :article_status_updated
  end

  def update_article_namespaces(statuses_synced)
    ArticleNamespacesManager.new(@course, statuses_synced:)
    @debugger.log_update_progress :article_namespaces_updated
  end

  def update_articles
    statuses_synced = should_update_article_status?
    update_article_status if statuses_synced
    update_article_namespaces(statuses_synced)
  end

  def update_average_pageviews
    AverageViewsImporter.update_outdated_average_views(@course, update_service: self)
    # update_caches summed the course views before these averages were fetched.
    # Reload so a rolled-back update_caches leaves no unsaved values to persist.
    CourseCacheManager.new(@course.reload).update_view_sum
    @debugger.log_update_progress :average_pageviews_updated
  end

  def update_caches
    ActiveRecord::Base.transaction do
      ArticlesCourses.update_required_caches_from_timeslices(@course)
      @debugger.log_update_progress :articles_courses_updated
      CoursesUsers.update_all_caches_from_timeslices(@course.courses_users)
      @debugger.log_update_progress :courses_users_updated
      @course.reload
      @course.update_cache_from_timeslices
      HistogramPlotter.delete_csv(course: @course) # clear cached structural completeness data
      @debugger.log_update_progress :course_cache_updated
    rescue StandardError => e
      log_error(e)
      raise ActiveRecord::Rollback
    end
  end

  def update_wikidata_stats
    wikidata = Wiki.get_or_create(language: nil, project: 'wikidata')
    timeslices = CourseWikiTimeslice.for_course_and_wiki(@course, wikidata)
    stats = timeslices.pluck(:stats)
    UpdateWikidataStatsTimeslice.new(@course).update_wikidata_statistics(stats)
    @debugger.log_update_progress :wikidata_stats_updated
  end

  def update_wiki_namespace_stats
    # Update each of the tracked namespaces, and remove stats data for any
    # namespaces that were previously tracked but are no longer tracked.
    UpdateWikiNamespaceStatsTimeslice.new(@course)
    @debugger.log_update_progress :wiki_namespace_stats_updated
  end

  # A full update gives the course fresh timeslices, so it is neither purgeable nor
  # finalized anymore: a finalized course's CSVs read the rebuilt timeslices instead of
  # the stored counts, and MarkPurgeableCourses flags the course again once it was last
  # updated long enough ago (see CoursePurgeChecks).
  def reset_purge_state
    return unless @full_update

    @course.remove_flag(:purgeable) if @course.purgeable?
    return unless @course.finalized?

    StoreTimesliceEditCounts.clear(@course)
    @course.remove_flag(:finalized)
  end

  def log_end_of_update
    @end_time = Time.zone.now.to_datetime
    UpdateLogger.update_course(@course,
                               'start_time' => @start_time,
                               'end_time' => @end_time,
                               'sentry_tag_uuid' => sentry_tag_uuid,
                               'error_count' => error_count,
                               'reference_counter_403_count' => reference_counter_403_count,
                               'too_many_requests_count' => too_many_requests_count,
                               'processed' => @processed,
                               'reprocessed' => @reprocessed,
                               'reaggregated' => @reaggregated)
  end

  def wikidata
    @course.wikis.find { |wiki| wiki.project == 'wikidata' }
  end

  def log_error(error)
    Sentry.capture_message "#{@course.title} update caches error: #{error}",
                           level: 'error'
  end

  TEN_MINUTES = 600
  def should_update_article_status?
    # Never run article status manager for courses that work only with a specific
    # list of articles.
    return false if @course.only_scoped_articles_course?
    return true if Features.wiki_ed?
    # To cut down on overwhelming the system
    # for courses with huge numbers of articles
    # to check, we skip this on Programs & Events Dashboard
    # for slow-updating courses.
    # This means we miss cases of article deletion
    # and namespace changes unless the article
    longest_update_time(@course).to_i < TEN_MINUTES
  end
end
