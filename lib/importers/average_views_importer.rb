# frozen_string_literal: true

require_dependency "#{Rails.root}/lib/wiki_pageviews"
require_dependency "#{Rails.root}/lib/errors/api_error_handling"

class AverageViewsImporter
  include ApiErrorHandling

  DAYS_UNTIL_OUTDATED = 14
  def self.update_outdated_average_views(course, update_service: nil)
    new(update_service).update_outdated_average_views(course)
  end

  def self.update_average_views(articles_courses, update_service: nil)
    new(update_service).update_average_views(articles_courses)
  end

  def initialize(update_service)
    @update_service = update_service
  end

  def update_outdated_average_views(course)
    articles_courses_ids = course.articles_courses.pluck(:id)

    ArticlesCourses.where(id: articles_courses_ids)
                   .where(average_views_updated_at: nil)
                   .includes(article: :wiki).find_in_batches(batch_size: 200) do |article_group|
      update_average_views(article_group)
    end

    ArticlesCourses.where(id: articles_courses_ids)
                   .where('average_views_updated_at < ?', DAYS_UNTIL_OUTDATED.days.ago)
                   .includes(article: :wiki).find_in_batches(batch_size: 200) do |article_group|
      update_average_views(article_group)
    end
  end

  # We get some 429 / too many requests errors with 8
  MAX_HTTP_CONCURRENCY = 3
  def update_average_views(articles_courses)
    pool = Concurrent::FixedThreadPool.new(MAX_HTTP_CONCURRENCY)
    average_views = Concurrent::Hash.new
    # The pool drops exceptions raised in its threads, so each one is caught and
    # collected here, then reported from this thread once the pool is done.
    errors = Concurrent::Array.new
    time = Time.zone.today

    # Get the average views data and put it into a concurrency-safe datastructure
    articles_courses.each do |article_course|
      next if article_course.first_revision.nil?
      pool.post { update_average_views_for_article(article_course, average_views, time, errors) }
    end

    pool.shutdown && pool.wait_for_termination # Block here until pool is done.

    # Report before saving, so the errors are not lost if the save raises.
    log_errors(errors)
    # Now, take all the average views and save them to the DB in one fell swoop!
    ArticlesCourses.update(average_views.keys, average_views.values)
  end

  private

  def update_average_views_for_article(article_course, average_views, time, errors)
    can_update = (1.day.ago - article_course.first_revision) > 1.day

    # If not enough time has passed since first revision, return
    return unless can_update

    average_views[article_course.id] = {
      average_views: WikiPageviews.new(article_course.article)
                                  .average_views_from_date(article_course.first_revision),
      average_views_updated_at: time
    }
  rescue StandardError => e
    errors << e
  end

  # Rate limits only go into the update's too_many_requests_count (the counter
  # Replica and WikiApi also use), not to Sentry: the articles are retried on the
  # next update, and they are frequent. Other errors go to Sentry once per class,
  # so a burst of identical failures sends one event without hiding a different
  # one, and every failure counts towards the update's error count.
  def log_errors(errors)
    rate_limited, others = errors.partition do |error|
      error.is_a?(WikiPageviews::TooManyRequestsError)
    end
    @update_service&.record_too_many_requests(rate_limited.count) if rate_limited.any?
    others.group_by(&:class).each_value do |same_class|
      log_error(same_class.first, update_service: @update_service,
                sentry_extra: { new_errors_count: same_class.count })
    end
  end

  TYPICAL_ERRORS = [EOFError, Errno::ETIMEDOUT, Errno::ENETUNREACH, SocketError,
                    Net::ReadTimeout, Net::OpenTimeout].freeze
end
