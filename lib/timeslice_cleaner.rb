# frozen_string_literal: true

require_dependency "#{Rails.root}/lib/cleaner_helper"

#= Removes/resets ArticleCourseTimeslice, CourseUserWikiTimeslice, CourseWikiTimeslice
#= and ArticleCourseUserWikiTimeslice records.
class TimesliceCleaner
  include CleanerHelper

  def initialize(course)
    @course = course
  end

  # Deletes every timeslice record for the course across the four timeslice
  # tables (ACUWT, ACT, CUWT, CWT). Used when fully deleting a course.
  # Deletes in primary-key batches so each transaction stays small and ids are
  # never loaded into memory wholesale.
  def delete_all_timeslices_for_course
    delete_all_article_course_user_wiki_timeslices
    delete_all_article_course_timeslices
    delete_all_course_user_wiki_timeslices
    delete_all_course_wiki_timeslices
  end

  # Deletes the timeslices of an old course that is no longer updated, keeping the
  # article timeslices of its deleted articles: their articles_courses records are
  # already gone, so those timeslices are the only source of their Articles CSV rows.
  # Only the course's own article timeslice table is kept: ACUWT for ACUWT courses,
  # ACT otherwise.
  def delete_timeslices_for_purge
    kept, dropped = article_timeslice_tables
    delete_in_batches(kept.where(course: @course).where.not(article_id: deleted_article_ids))
    delete_in_batches(dropped.where(course: @course))
    delete_all_course_user_wiki_timeslices
    delete_all_course_wiki_timeslices
  end

  def delete_all_article_course_user_wiki_timeslices
    delete_in_batches(ArticleCourseUserWikiTimeslice.where(course: @course))
  end

  def delete_all_article_course_timeslices
    delete_in_batches(ArticleCourseTimeslice.where(course: @course))
  end

  def delete_all_course_user_wiki_timeslices
    delete_in_batches(CourseUserWikiTimeslice.where(course: @course))
  end

  def delete_all_course_wiki_timeslices
    delete_in_batches(CourseWikiTimeslice.where(course: @course))
  end

  # Deletes course user wiki timeslices records for removed course users
  # Takes a collection of user ids
  def delete_course_user_timeslices_for_deleted_course_users(user_ids)
    return if user_ids.empty?

    delete_in_batches(CourseUserWikiTimeslice.where(course: @course, user_id: user_ids))
  end

  # Deletes course wiki timeslices records for removed course wikis
  # Deletes course user timeslices records for removed course wiki
  # Deletes article course timeslices records for removed course wiki
  # Deletes article course user wiki timeslices records for removed course wiki
  # Takes a collection of wiki ids
  def delete_timeslices_for_deleted_course_wikis(wiki_ids)
    return if wiki_ids.empty?
    delete_existing_course_wiki_timeslices(wiki_ids)
    delete_existing_course_user_wiki_timeslices(wiki_ids)
    delete_existing_article_course_timeslices(wiki_ids)
    delete_existing_article_course_user_wiki_timeslices(wiki_ids)
  end

  # Deletes timeslices records in the period [start_date, end_date]
  def delete_timeslices_for_period(wikis, start_date, end_date)
    delete_course_wiki_timeslices_for_period(wikis, start_date, end_date)
    delete_course_user_wiki_timeslices_for_period(wikis, start_date, end_date)
    delete_article_course_timeslices_for_period(wikis, start_date, end_date)
    delete_article_course_user_wiki_timeslices_for_period(wikis, start_date, end_date)
  end

  # Deletes course wiki timeslices records with a date prior to the current start date
  def delete_course_wiki_timeslices_prior_to_start_date
    delete_in_batches(CourseWikiTimeslice.where(course: @course).where('end <= ?', @course.start))
  end

  # Deletes course wiki timeslices records with a start date later than the current end date
  def delete_course_wiki_timeslices_after_end_date
    wikis = @course.wikis
    delete_course_wiki_timeslices_after_date(wikis, @course.end)
  end

  # Deletes course wiki timeslices records with a start date later than the specific given date
  def delete_course_wiki_timeslices_after_date(wikis, date)
    timeslices = CourseWikiTimeslice.where(course: @course).where(wiki: wikis)
                                    .where('start > ?', date)
    delete_in_batches(timeslices)
  end

  # Deletes course user wiki timeslices records with a start date later than the
  # specific given date
  def delete_course_user_wiki_timeslices_after_date(wikis, date)
    timeslices = CourseUserWikiTimeslice.where(course: @course).where(wiki: wikis)
                                        .where('start > ?', date)
    delete_in_batches(timeslices)
  end

  # Deletes article course user wiki timeslices records with a start date later than
  # the specific given date (the surviving rows for affected articles are touched)
  def delete_article_course_user_wiki_timeslices_after_date(wikis, date)
    timeslices = ArticleCourseUserWikiTimeslice.where(course: @course).where(wiki: wikis)
                                               .where('start > ?', date)
    delete_acuwt_and_touch_articles(timeslices)
  end

  # Deletes article course timeslices records with a start date later than the
  # specific given date
  def delete_article_course_timeslices_after_date(wikis, date)
    # Collect the ids of articles to be deleted
    article_ids = @course.articles_from_timeslices_legacy(wikis).pluck(:id)

    timeslices = ArticleCourseTimeslice.where(course: @course).where(article_id: article_ids)
                                       .where('start > ?', date)
    delete_in_batches(timeslices)
  end

  # Deletes course user wiki timeslices records with a date prior to the current start date
  def delete_course_user_wiki_timeslices_prior_to_start_date
    delete_in_batches(CourseUserWikiTimeslice.where(course: @course)
                                             .where('end <= ?', @course.start))
  end

  # Deletes course user wiki timeslices records with a start date later than the current end date
  def delete_course_user_wiki_timeslices_after_end_date
    delete_course_user_wiki_timeslices_after_date(@course.wikis, @course.end)
  end

  # Deletes article course user wiki timeslices records with a date prior to the
  # current start date (the surviving rows for affected articles are touched).
  # Returns the ids of the affected articles.
  def delete_article_course_user_wiki_timeslices_prior_to_start_date
    timeslices = ArticleCourseUserWikiTimeslice.where(course: @course)
                                               .where('end <= ?', @course.start)
    delete_acuwt_and_touch_articles(timeslices)
  end

  # Deletes article course user wiki timeslices records with a start date later than
  # the current end date. Returns the ids of the affected articles.
  def delete_article_course_user_wiki_timeslices_after_end_date
    delete_article_course_user_wiki_timeslices_after_date(@course.wikis, @course.end)
  end

  # Marks CWT rows as needs_reaggregation for every (wiki, start) period covered by the given
  # ACUWT records, without touching the ACT and CUWT rows for those periods. The reaggregation
  # pass rebuilds one ACT row per article and one CUWT row per user holding an ACUWT row in the
  # period, so as long as the caller keeps its ACUWT rows, every row that could be stale is
  # rewritten in place and deleting it first would only turn an update into a delete plus an
  # insert. Whatever changed (namespace, scope, tracked flag, re-scored values) is recomputed
  # by the rebuild.
  # Callers that delete the ACUWT rows themselves must use
  # reset_timeslices_for_reaggregation_from_acuwt instead, since the rebuild no longer covers
  # the rows those records would have produced.
  # Takes an ActiveRecord::Relation of ArticleCourseUserWikiTimeslice records.
  def mark_timeslices_for_reaggregation_from_acuwt(acuwt_records)
    return if acuwt_records.empty?

    wikis_and_starts = acuwt_records.pluck(:wiki_id, :start).uniq

    mark_timeslices_for_reaggregation(wikis_and_starts)
  end

  # Marks CWT rows as needs_reaggregation for every (wiki, start) period covered
  # by the given ACUWT records, and deletes the ACT and CUWT rows for those
  # periods so they are cleanly re-derived during the next reaggregation pass.
  # Only for callers that delete the ACUWT records afterwards: the reaggregation pass derives
  # the rows it rebuilds from the surviving ACUWT rows, so it would leave these ones behind.
  # Every other caller wants mark_timeslices_for_reaggregation_from_acuwt.
  # Takes an ActiveRecord::Relation of ArticleCourseUserWikiTimeslice records.
  def reset_timeslices_for_reaggregation_from_acuwt(acuwt_records)
    return if acuwt_records.empty?

    wikis_and_starts = acuwt_records.pluck(:wiki_id, :start).uniq

    mark_timeslices_for_reaggregation(wikis_and_starts)
    delete_article_course_timeslices_for_acuwt_pairs(acuwt_records)
    delete_course_user_wiki_timeslices_for_acuwt_pairs(wikis_and_starts)
  end

  # Marks CWT rows as needs_update for every (wiki, start) period covered by the
  # given ACUWT records, and deletes the ACT, CUWT and ACUWT rows for those
  # periods. Unlike reset_timeslices_for_reaggregation_from_acuwt, this triggers a
  # real re-fetch (needed for history merges / undeleted duplicates, where
  # revisions must be re-ingested and re-attributed): the full re-fetch
  # regenerates the whole period from scratch, so the existing ACUWT rows (and the
  # ACT/CUWT rows derived from them) are deleted up front to avoid stale rows for
  # articles/users that no longer have revisions in the period. This is the
  # opposite of the reaggregation primitive, which keeps ACUWT because it re-derives
  # from those rows without re-fetching.
  # Takes an ActiveRecord::Relation of ArticleCourseUserWikiTimeslice records.
  def reset_timeslices_for_update_from_acuwt(acuwt_records)
    return if acuwt_records.empty?

    wikis_and_starts = acuwt_records.pluck(:wiki_id, :start).uniq

    mark_timeslices_for_update(wikis_and_starts)
    # ACT is only deleted for the passed articles (it has no wiki_id, so it can't
    # be targeted by whole (wiki, start) period like ACUWT/CUWT below). This can
    # leave stale ACT rows for other articles in the period that drop to zero
    # revisions on re-fetch, mirroring how the legacy reset scoped ACT deletion.
    # We accept it rather than widening the delete, since the ACT table is slated
    # for removal soon.
    delete_article_course_timeslices_for_acuwt_pairs(acuwt_records)
    delete_course_user_wiki_timeslices_for_acuwt_pairs(wikis_and_starts)
    delete_article_course_user_wiki_timeslices_for_pairs(wikis_and_starts)
  end

  # Deletes ACUWT records for users removed from the course (the surviving rows for
  # affected articles are touched).
  # Takes a collection of user ids.
  def delete_acuwt_for_deleted_course_users(user_ids)
    return if user_ids.empty?

    delete_acuwt_and_touch_articles(ArticleCourseUserWikiTimeslice.where(course: @course,
                                                                         user_id: user_ids))
  end

  # Resets course wiki timeslices. This involves:
  # - Marking timeslices as needs_update for dates with associated article course timeslices
  # - Deleting given article course timeslices if no soft
  # - Deleting course user wiki timeslices for those dates and wikis
  # Takes an ActiveRecord::Relation of article course timeslices
  def reset_timeslices_that_need_update_from_article_timeslices(timeslices,
                                                                wiki: nil,
                                                                soft: false)
    return if timeslices.empty?

    wikis_and_starts = get_wiki_and_start_dates_to_reprocess(timeslices, wiki)

    # Prepare the list of tuples for SQL
    tuples_list = wikis_and_starts.map do |wiki_id, start_date|
      "(#{wiki_id}, '#{start_date}')"
    end.join(', ')

    # Perform the query using raw SQL for specific (wiki_id, start_date) pairs
    course_wiki_timeslices = CourseWikiTimeslice.where(course: @course)
                                                .where("(wiki_id, start) IN (#{tuples_list})")

    # Update all CourseWikiTimeslice records with matching course, wiki and start dates
    course_wiki_timeslices.update_all(needs_update: true) # rubocop:disable Rails/SkipsModelValidations

    delete_in_batches(timeslices) unless soft

    # Perform the query using raw SQL for specific (wiki_id, start_date) pairs
    cuw_imeslices = CourseUserWikiTimeslice.where(course: @course)
                                           .where("(wiki_id, start) IN (#{tuples_list})")

    delete_in_batches(cuw_imeslices)
  end

  private

  # Returns [kept, dropped]: the course's own article timeslice table first.
  def article_timeslice_tables
    tables = [ArticleCourseUserWikiTimeslice, ArticleCourseTimeslice]
    @course.use_acuwt? ? tables : tables.reverse
  end

  # Ids of the deleted articles among the course's own article timeslices.
  def deleted_article_ids
    timeslices = article_timeslice_tables.first.where(course: @course)
    Article.where(deleted: true, id: timeslices.select(:article_id)).pluck(:id)
  end

  # Deletes existing course wiki timeslices for a collection of wiki ids
  def delete_existing_course_wiki_timeslices(wiki_ids)
    delete_in_batches(CourseWikiTimeslice.where(course_id: @course.id, wiki_id: wiki_ids))
  end

  # Deletes existing course user wiki timeslices for a collection of wiki ids
  def delete_existing_course_user_wiki_timeslices(wiki_ids)
    delete_in_batches(CourseUserWikiTimeslice.where(course_id: @course.id, wiki_id: wiki_ids))
  end

  # Deletes existing article course user wiki timeslices for a collection of wiki ids
  def delete_existing_article_course_user_wiki_timeslices(wiki_ids)
    delete_in_batches(ArticleCourseUserWikiTimeslice.where(course_id: @course.id,
                                                           wiki_id: wiki_ids))
  end

  # Course timeslices of the given model matching the given (id, start) pairs.
  def timeslices_for_pairs(model, id_column, pairs)
    tuples = pairs.map do |id, s|
      "(#{id}, '#{s.strftime('%Y-%m-%d %H:%M:%S')}')"
    end.join(', ')
    model.where(course: @course).where("(#{id_column}, start) IN (#{tuples})")
  end

  def mark_timeslices_for_reaggregation(wikis_and_starts)
    timeslices_for_pairs(CourseWikiTimeslice, :wiki_id, wikis_and_starts)
      .update_all(needs_reaggregation: true) # rubocop:disable Rails/SkipsModelValidations
  end

  def mark_timeslices_for_update(wikis_and_starts)
    timeslices_for_pairs(CourseWikiTimeslice, :wiki_id, wikis_and_starts)
      .update_all(needs_update: true) # rubocop:disable Rails/SkipsModelValidations
  end

  def delete_article_course_timeslices_for_acuwt_pairs(acuwt_records)
    article_starts = acuwt_records.pluck(:article_id, :start).uniq
    return if article_starts.empty?

    delete_in_batches(timeslices_for_pairs(ArticleCourseTimeslice, :article_id, article_starts))
  end

  def delete_course_user_wiki_timeslices_for_acuwt_pairs(wikis_and_starts)
    delete_in_batches(timeslices_for_pairs(CourseUserWikiTimeslice, :wiki_id, wikis_and_starts))
  end

  # Deletes the given ACUWT records and touches the surviving ACUWT rows of the
  # affected articles, so their articles courses caches are updated during the
  # next update (see ArticlesCourses.articles_with_updated_timeslices).
  # Returns the ids of the affected articles.
  def delete_acuwt_and_touch_articles(timeslices)
    article_ids = timeslices.distinct.pluck(:article_id)
    delete_in_batches(timeslices)
    # rubocop:disable Rails/SkipsModelValidations
    article_ids.each_slice(DELETE_BATCH_SIZE) do |slice|
      ArticleCourseUserWikiTimeslice.where(course: @course, article_id: slice)
                                    .touch_all(:updated_at)
    end
    # rubocop:enable Rails/SkipsModelValidations
    article_ids
  end

  def delete_article_course_user_wiki_timeslices_for_pairs(wikis_and_starts)
    delete_in_batches(timeslices_for_pairs(ArticleCourseUserWikiTimeslice, :wiki_id,
                                           wikis_and_starts))
  end

  # Deletes existing article course timeslices for a collection of wiki ids
  def delete_existing_article_course_timeslices(wiki_ids)
    # Collect the ids of articles to be deleted
    article_ids = @course.articles_from_timeslices_legacy(wiki_ids).pluck(:id)

    delete_in_batches(ArticleCourseTimeslice.where(course_id: @course.id, article_id: article_ids))
  end

  # Returns (wiki, start) tuples for timeslices to reprocess
  def get_wiki_and_start_dates_to_reprocess(article_course_timeslices, wiki = nil)
    # Extract article IDs and start dates as unique pairs
    articles_and_starts = article_course_timeslices.map do |timeslice|
      [timeslice.article_id, timeslice.start.strftime('%Y-%m-%d %H:%M:%S')]
    end.uniq

    return articles_and_starts.map { |_, start| [wiki.id, start] }.uniq if wiki

    # Fetch articles and map article IDs to their corresponding wiki IDs
    id_to_wiki_map = Article.where(id: articles_and_starts.map(&:first))
                            .index_by(&:id)
                            .transform_values(&:wiki_id)

    # Return unique combinations of wiki IDs and start dates
    articles_and_starts.map { |article_id, start| [id_to_wiki_map[article_id], start] }.uniq
  end

  # Deletes course wiki timeslices records in the period [start_date, end_date]
  def delete_course_wiki_timeslices_for_period(wikis, start_date, end_date)
    timeslices = CourseWikiTimeslice.where(course: @course).where(wiki: wikis)
                                    .where('start >= ?', start_date)
                                    .where('end <= ?', end_date)
    delete_in_batches(timeslices)
  end

  # Deletes course user wiki timeslices records in the period [start_date, end_date]
  def delete_course_user_wiki_timeslices_for_period(wikis, start_date, end_date)
    timeslices = CourseUserWikiTimeslice.where(course: @course).where(wiki: wikis)
                                        .where('start >= ?', start_date)
                                        .where('end <= ?', end_date)
    delete_in_batches(timeslices)
  end

  # Deletes article course user wiki timeslices records in the period [start_date, end_date].
  # ACUWT rows are keyed by (course, wiki, article, user, start, end), so rows written for a
  # period that no longer exists as a timeslice (for example, after that period was split)
  # would otherwise linger and keep contributing to the aggregations derived from ACUWT.
  def delete_article_course_user_wiki_timeslices_for_period(wikis, start_date, end_date)
    timeslices = ArticleCourseUserWikiTimeslice.where(course: @course).where(wiki: wikis)
                                               .where('start >= ?', start_date)
                                               .where('end <= ?', end_date)
    delete_in_batches(timeslices)
  end

  # Deletes article course timeslices records in the period [start_date, end_date]
  def delete_article_course_timeslices_for_period(wikis, start_date, end_date)
    # Collect the ids of articles to be deleted
    article_ids = @course.articles_from_timeslices_legacy(wikis).pluck(:id)

    timeslices = ArticleCourseTimeslice.where(course: @course).where(article_id: article_ids)
                                       .where('start >= ?', start_date)
                                       .where('end <= ?', end_date)
    delete_in_batches(timeslices)
  end
end
