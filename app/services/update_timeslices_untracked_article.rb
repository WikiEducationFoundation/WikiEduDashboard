# frozen_string_literal: true

require_dependency "#{Rails.root}/lib/timeslice_cleaner"
require_dependency "#{Rails.root}/lib/articles_courses_cleaner"
require_dependency "#{Rails.root}/lib/revision_data_manager"

class UpdateTimeslicesUntrackedArticle
  def initialize(course)
    @course = course
    @timeslice_cleaner = TimesliceCleaner.new(course)
  end

  def run
    # Get the untracked articles courses
    untracked_articles = @course.articles_courses.not_tracked.pluck(:article_id)
    tracked_articles = @course.articles_courses.tracked.pluck(:article_id)

    untrack_acuwt(untracked_articles)
    retrack_acuwt(tracked_articles)
  end

  private

  def untrack_acuwt(article_ids)
    return if article_ids.empty?
    acuwt = ArticleCourseUserWikiTimeslice
              .where(course: @course, article_id: article_ids, tracked: true)
    return if acuwt.empty?
    @timeslice_cleaner.mark_timeslices_for_reaggregation_from_acuwt(acuwt)
    acuwt.update_all(tracked: false) # rubocop:disable Rails/SkipsModelValidations
  end

  def retrack_acuwt(article_ids)
    return if article_ids.empty?
    acuwt = ArticleCourseUserWikiTimeslice
              .where(course: @course, article_id: article_ids, tracked: false)
    return if acuwt.empty?
    @timeslice_cleaner.mark_timeslices_for_reaggregation_from_acuwt(acuwt)
    acuwt.update_all(tracked: true) # rubocop:disable Rails/SkipsModelValidations
  end
end
