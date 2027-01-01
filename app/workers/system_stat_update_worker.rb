# frozen_string_literal: true

#= SystemStatUpdateWorker
# Enqueued by DailyUpdate after the daily update cycle completes,
# ensuring course caches are fresh before computing the snapshot.
# Computes system-wide metrics across all non-private programs
# and upserts a single row into the system_stats table for today.
class SystemStatUpdateWorker
  include Sidekiq::Worker
  sidekiq_options queue: 'daily_update', lock: :until_executed

  def perform
    snapshot_date = Time.zone.today
    Rails.logger.info { "SystemStatUpdateWorker: computing stats for #{snapshot_date}" }

    stats = compute_stats
    SystemStat.upsert(
      stats.merge(snapshot_date: snapshot_date)
    )

    Rails.logger.info { "SystemStatUpdateWorker: upserted snapshot for #{snapshot_date}" }
  end

  private

  def compute_stats
    courses = Course.nonprivate

    {
      total_edits: courses.sum(:revision_count),
      total_article_views: courses.sum(:view_sum),
      total_articles_improved: courses.sum(:article_count),
      total_articles_created: courses.sum(:new_article_count),
      active_programs_count: courses.strictly_current.count,
      archived_programs_count: courses.archived.count,
      new_editors_count: compute_new_editors_count,
      new_editors_count_with_preregistration: compute_new_editors_count_with_preregistration,
      retained_new_editors_count: compute_retained_new_editors_count,
      active_facilitators_count: compute_active_facilitators_count,
      total_characters_added: courses.sum(:character_sum),
      wiki_stats: compute_wiki_stats(courses)
    }
  end

  def compute_retained_new_editors_count
    CoursesUsers
      .joins(:course, :user)
      .where(courses: { private: false },
             role: CoursesUsers::Roles::STUDENT_ROLE,
             retained_after_course: true)
      .where(NewEditorDateConditions::DURING_PROGRAM)
      .distinct
      .count('users.id')
  end

  # New editors (original definition): students who registered their
  # Wikipedia account during the program period (start to end).
  def compute_new_editors_count
    new_editor_base_scope
      .where(NewEditorDateConditions::DURING_PROGRAM)
      .distinct
      .count
  end

  # New editors (WMF definition): includes students who registered up to
  # 60 days before the program start.
  def compute_new_editors_count_with_preregistration
    new_editor_base_scope
      .where(NewEditorDateConditions::WITH_PREREGISTRATION)
      .distinct
      .count
  end

  # Active facilitators: unique instructors with at least one
  # currently running program (today between start and end).
  def compute_active_facilitators_count
    CoursesUsers
      .joins(:course)
      .where(role: CoursesUsers::Roles::INSTRUCTOR_ROLE)
      .merge(Course.nonprivate.strictly_current)
      .distinct
      .count(:user_id)
  end

  # Per-wiki breakdown. Edits and articles created count toward the wiki where
  # they were made. Programs are counted twice: by home wiki, and by every wiki
  # a course tracks. New and retained editors are grouped by home wiki.
  # Uses string keys for consistent serialization round-tripping.
  def compute_wiki_stats(courses)
    counts = {
      'edits' => compute_edits_by_wiki(courses),
      'programs' => courses.group(:home_wiki_id).count,
      'tracked_programs' => compute_tracked_programs_by_wiki(courses),
      'articles_created' => compute_articles_created_by_wiki(courses),
      'new_editors_with_preregistration' => compute_new_editors_with_preregistration_by_wiki,
      'retained_editors' => compute_retained_editors_by_wiki
    }
    wiki_ids = counts.values.flat_map(&:keys).uniq
    Wiki.where(id: wiki_ids).each_with_object({}) do |wiki, stats|
      stats[wiki.domain] = counts.transform_values { |by_wiki| by_wiki[wiki.id].to_i }
    end
  end

  # Edits on each wiki, from CourseWikiTimeslice records. Courses whose
  # timeslices were purged use the per-wiki edits stored before the purge
  # (see StoreTimesliceEditCounts). Older courses that have neither still
  # count their revision_count toward the home wiki.
  def compute_edits_by_wiki(courses)
    stored = stored_edits_by_wiki(courses)
    timeslices = CourseWikiTimeslice.where(course_id: courses.select(:id))
                                    .where.not(course_id: stored.keys)
    edits = timeslices.group(:wiki_id).sum(:revision_count)
    add_edits(edits, home_wiki_edits(courses, stored.keys + timeslices.distinct.pluck(:course_id)))
    stored.each_value { |edits_by_wiki| add_edits(edits, edits_by_wiki) }
    edits
  end

  def home_wiki_edits(courses, excluded_course_ids)
    courses.where.not(id: excluded_course_ids).group(:home_wiki_id).sum(:revision_count)
  end

  def add_edits(edits, edits_by_wiki)
    edits_by_wiki.each { |wiki_id, count| edits[wiki_id.to_i] = edits[wiki_id.to_i].to_i + count }
  end

  # Returns { course_id => { wiki_id => edits } }. The SQL filter keeps from
  # deserializing the stats of every course.
  def stored_edits_by_wiki(courses)
    key = StoreTimesliceEditCounts::WIKI_KEY
    CourseStat.where(course_id: courses.select(:id))
              .where('stats_hash LIKE ?', "%#{key}%")
              .to_h { |course_stat| [course_stat.course_id, course_stat.stats_hash[key]] }
              .compact
  end

  def compute_tracked_programs_by_wiki(courses)
    CoursesWikis.where(course_id: courses.select(:id))
                .group(:wiki_id)
                .distinct
                .count(:course_id)
  end

  def compute_articles_created_by_wiki(courses)
    ArticlesCourses.where(course_id: courses.select(:id))
                   .tracked.live.new_article
                   .group('articles.wiki_id')
                   .count
  end

  def compute_new_editors_with_preregistration_by_wiki
    new_editor_base_scope
      .where(NewEditorDateConditions::WITH_PREREGISTRATION)
      .group('courses.home_wiki_id')
      .distinct
      .count('users.id')
  end

  def compute_retained_editors_by_wiki
    CoursesUsers
      .joins(:course, :user)
      .where(courses: { private: false },
             role: CoursesUsers::Roles::STUDENT_ROLE,
             retained_after_course: true)
      .where(NewEditorDateConditions::DURING_PROGRAM)
      .group('courses.home_wiki_id')
      .distinct
      .count('users.id')
  end

  # Base scope for new editor queries: students in non-private courses.
  def new_editor_base_scope
    User.joins(courses_users: :course)
        .where(courses: { private: false },
               courses_users: { role: CoursesUsers::Roles::STUDENT_ROLE })
  end
end
