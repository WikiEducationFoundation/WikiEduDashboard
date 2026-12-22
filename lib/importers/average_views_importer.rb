# frozen_string_literal: true

require_dependency "#{Rails.root}/lib/errors/api_error_handling"
require_dependency "#{Rails.root}/lib/wiki_pageviews"

class AverageViewsImporter
  include ApiErrorHandling

  TYPICAL_ERRORS = [EOFError, Errno::ETIMEDOUT, Errno::ENETUNREACH, SocketError,
                    Net::ReadTimeout, Net::OpenTimeout].freeze
  DAYS_UNTIL_OUTDATED = 14
  def self.update_outdated_average_views(course, update_service: nil)
    articles_courses_ids = course.articles_courses.pluck(:id)

    ArticlesCourses.where(id: articles_courses_ids)
                   .where(average_views_updated_at: nil)
                   .includes(article: :wiki).find_in_batches(batch_size: 200) do |article_group|
      update_average_views(article_group, update_service:)
    end

    ArticlesCourses.where(id: articles_courses_ids)
                   .where('average_views_updated_at < ?', DAYS_UNTIL_OUTDATED.days.ago)
                   .includes(article: :wiki).find_in_batches(batch_size: 200) do |article_group|
      update_average_views(article_group, update_service:)
    end
  end

  # We get some 429 / too many requests errors with 8
  MAX_HTTP_CONCURRENCY = 3
  def self.update_average_views(articles_courses, update_service: nil)
    pool = Concurrent::FixedThreadPool.new(MAX_HTTP_CONCURRENCY)
    average_views = Concurrent::Hash.new
    errors = Concurrent::Array.new
    time = Time.zone.today

    articles_courses.each do |article_course|
      next if article_course.first_revision.nil?
      pool.post do
        update_average_views_for_article(article_course, average_views, time)
      rescue StandardError => e
        errors << e
      end
    end

    pool.shutdown
    pool.wait_for_termination

    new.log_error_batch(errors, update_service:) unless errors.empty?
    ArticlesCourses.update(average_views.keys, average_views.values)
  end

  def log_error_batch(errors, update_service:)
    errors.group_by(&:class).each_value do |group|
      if group.first.is_a?(WikiPageviews::TooManyRequestsError)
        update_service&.record_too_many_requests(group.size)
      else
        log_error(group.first, update_service:, sentry_extra: { new_errors_count: group.size })
      end
    end
  end

  def self.update_average_views_for_article(article_course, average_views, time)
    can_update = (1.day.ago - article_course.first_revision) > 1.day

    # If not enough time has passed since first revision, return
    return unless can_update

    average_views[article_course.id] = {
      average_views: WikiPageviews.new(article_course.article)
                                  .average_views_from_date(article_course.first_revision),
      average_views_updated_at: time
    }
  end
end
