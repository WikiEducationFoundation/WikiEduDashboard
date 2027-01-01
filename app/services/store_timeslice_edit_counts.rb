# frozen_string_literal: true

require_dependency "#{Rails.root}/lib/analytics/timeslice_edit_counts"

# Stores the edit counts that only article course timeslices hold in the course's
# CourseStat, so the CSVs can still report them once the timeslices are purged.
class StoreTimesliceEditCounts
  NAMESPACE_KEY = 'edits_by_namespace'
  WIKI_KEY = 'edits_by_wiki'
  STATS_HASH_KEYS = [NAMESPACE_KEY, WIKI_KEY].freeze

  def initialize(course)
    @course = course
    store
  end

  # Removes the stored counts, once the course has timeslices again.
  def self.clear(course)
    course_stat = course.course_stat
    return unless course_stat

    course_stat.stats_hash.except!(*STATS_HASH_KEYS)
    course_stat.save!
  end

  private

  def store
    course_stat = CourseStat.find_or_create_by(course_id: @course.id)
    course_stat.stats_hash[NAMESPACE_KEY] = TimesliceEditCounts.by_namespace(@course)
    store_edits_by_wiki(course_stat)
    course_stat.save!
  end

  # A course with no article timeslices (one never updated through the timeslice
  # system) has no per-wiki counts to store. An empty breakdown would read as zero
  # edits on every wiki, so the key is left out and the site-wide stats keep crediting
  # its revision_count to the home wiki (see SystemStatUpdateWorker). The check reads
  # the same table as TimesliceEditCounts.by_wiki.
  def store_edits_by_wiki(course_stat)
    if @course.scoped_article_timeslices.exists?
      course_stat.stats_hash[WIKI_KEY] = TimesliceEditCounts.by_wiki(@course)
    else
      course_stat.stats_hash.delete(WIKI_KEY)
    end
  end
end
