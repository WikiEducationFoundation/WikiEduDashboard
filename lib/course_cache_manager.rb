# frozen_string_literal: true

require_dependency "#{Rails.root}/lib/revision_stat_timeslice"
require_dependency "#{Rails.root}/lib/course_training_progress_manager"
require_dependency "#{Rails.root}/lib/word_count"

#= Service for updating the counts that are cached on Course objects
class CourseCacheManager
  def initialize(course)
    @course = course
  end

  # Expects a CourseWikiTimeslice::ActiveRecord_Associations_CollectionProxy to
  # calculate course caches
  def update_cache_from_timeslices(course_wiki_timeslices)
    update_character_sum_from_timeslices(course_wiki_timeslices)
    @course.references_count = course_wiki_timeslices.sum(&:references_count)
    @course.revision_count = course_wiki_timeslices.sum(&:revision_count)
    update_view_sum_based_on_first_revision
    update_user_count
    update_trained_count
    update_recent_revision_count_from_timeslices
    update_article_count
    update_new_article_count
    update_upload_count
    update_uploads_in_use_count
    update_upload_usages_count
    @course.save
  end

  def update_user_count
    @course.user_count = @course.students.size
    @course.save
  end

  # Recalculates only the view sum, for when average views are fetched after
  # the rest of the course caches were updated.
  def update_view_sum
    update_view_sum_based_on_first_revision
    @course.save
  end

  private

  ##################
  # Cache updaters #
  ##################

  # Character sums represent prose added to wikitext wikis, so timeslices for
  # excluded wikis do not count towards them. See WordCount::EXCLUDED_PROJECTS.
  # Reference and revision counts still include every wiki the course tracks.
  def update_character_sum_from_timeslices(course_wiki_timeslices)
    excluded_wiki_ids = WordCount.excluded_wiki_ids
    counted = course_wiki_timeslices.reject do |timeslice|
      excluded_wiki_ids.include?(timeslice.wiki_id)
    end
    @course.character_sum = counted.sum(&:character_sum)
  end

  def update_view_sum_based_on_first_revision
    # This query calculates the views for the entire course based on the first revision for
    # every article course and the average views for every article (related to an article course).
    # The view count for a single article is: (days from first revision to today) * average views
    # It's enterely done on the SQL side because is much faster that way.
    view_sum = @course.articles_courses
                      .tracked
                      .live
                      .where.not(average_views: nil)
                      .where.not(first_revision: nil)
                      .sum('FLOOR(DATEDIFF(UTC_TIMESTAMP(),
                      articles_courses.first_revision) * articles_courses.average_views)')
    @course.view_sum = view_sum
  end

  def update_trained_count
    # The cutoff date represents the switch from on-wiki training, indicated by
    # the 'trained' attribute of a User, to the in-dashboard training module
    # system introduced for the beginning of 2016. For courses after the cutoff
    # date, 'trained_count' is represents the count of students who don't have
    # assigned training modules that are overdue.
    trained_count = if past_training_cutoff?
                      @course.students_up_to_date_with_training.count
                    else
                      @course.students.trained.size
                    end
    @course.trained_count = trained_count
  end

  def update_recent_revision_count_from_timeslices
    @course.recent_revision_count = RevisionStatTimeslice.new(@course).recent_revisions_for_course
  end

  def update_article_count
    @course.article_count = @course.edited_articles_courses.count
  end

  def update_new_article_count
    @course.new_article_count = @course.new_articles_courses.count
  end

  def update_upload_count
    @course.upload_count = @course.uploads.count
  end

  def update_uploads_in_use_count
    @course.uploads_in_use_count = @course.uploads_in_use.count
  end

  def update_upload_usages_count
    @course.upload_usages_count = @course.uploads_in_use.sum(:usage_count)
  end

  ############
  # Helplers #
  ############

  def past_training_cutoff?
    CourseTrainingProgressManager.dashboard_training?(@course)
  end
end
