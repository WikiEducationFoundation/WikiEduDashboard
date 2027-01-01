# frozen_string_literal: true

require_dependency "#{Rails.root}/lib/word_count"
require_dependency "#{Rails.root}/lib/course_training_progress_manager"

#= Utilities for calcuating statistics for course activity
class CourseStatistics
  ################
  # Entry points #
  ################

  def initialize(course_ids, opts = {})
    @course_ids = course_ids
    @opts = opts
    find_course_counts
    find_upload_ids
    find_upload_usage
    find_user_counts
    find_trained_student_count
    find_new_article_ids
    find_edited_article_ids
  end

  # For a set of course ids, generate a human-readable summary of what the users
  # in those courses contributed.
  # rubocop:disable Metrics/MethodLength
  def report_statistics
    report = {
      course_count: @course_ids.uniq.count,
      students_excluding_instructors: @pure_student_ids.count,
      trained_students: @trained_student_count,
      characters_added: @characters_added,
      words_added: @words_added,
      revisions: @revision_count,
      articles_edited: @edited_article_ids.count,
      articles_created: @surviving_article_ids.count,
      articles_deleted: @deleted_article_ids.count,
      references_added: @references_added,
      file_uploads: @upload_ids.count,
      files_in_use: @used_count,
      global_usages: @usage_count,
      cumulative_page_views_estimate: @view_sum
    }

    report = { @opts[:campaign].to_sym => report } if @opts[:campaign]
    report
  end
  # rubocop:enable Metrics/MethodLength

  def articles_edited
    Article.where(id: @edited_article_ids)
  end

  ################
  # Calculations #
  ################

  private

  def find_course_counts
    @courses = Course.where(id: @course_ids)
    @view_sum = @courses.sum(:view_sum)
    @revision_count = @courses.sum(:revision_count)
  end

  def find_upload_ids
    @upload_ids = []
    @courses.each do |course|
      @upload_ids << course.uploads.pluck(:id)
    end
    @upload_ids = @upload_ids.flatten.uniq
  end

  def find_upload_usage
    used_uploads = CommonsUpload.where(id: @upload_ids).where('usage_count > 0')
    @used_count = used_uploads.count
    @upload_count = used_uploads.count
    @usage_count = used_uploads.sum(:usage_count)
  end

  def find_user_counts
    students = CoursesUsers.where(course_id: @course_ids, role: 0)
    @student_ids = students.pluck(:user_id).uniq
    @characters_added = students.sum(:character_sum_ms)
    @words_added = WordCount.from_characters(@characters_added)
    @references_added = students.sum(:references_count)
    nonstudents = CoursesUsers.where(course_id: @course_ids, role: [1, 2, 3, 4])
    @nonstudent_ids = nonstudents.pluck(:user_id).uniq
    @pure_student_ids = @student_ids - @nonstudent_ids
  end

  # A student counts as trained if they have no overdue training modules in any
  # of the courses: the same rule as each course's trained_count. Courses from
  # before dashboard training use the legacy on-wiki 'trained' flag instead.
  def find_trained_student_count
    untrained_ids = @courses.flat_map { |course| untrained_student_ids(course) }
    @trained_student_count = (@pure_student_ids - untrained_ids).count
  end

  def untrained_student_ids(course)
    if CourseTrainingProgressManager.dashboard_training?(course)
      course.students_with_overdue_training.map(&:id)
    else
      course.students.where(trained: false).pluck(:id)
    end
  end

  def find_new_article_ids
    @surviving_article_ids = live_mainspace_articles_courses.where(new_article: true)
                                                            .distinct.pluck(:article_id)
    @deleted_article_ids = deleted_new_article_ids
  end

  def find_edited_article_ids
    @edited_article_ids = live_mainspace_articles_courses.distinct.pluck(:article_id)
  end

  # Tracked articles_courses records of mainspace articles that still exist. Read from
  # articles_courses rather than timeslices, since finalized courses have their
  # timeslices purged. Doesn't use the tracked and live scopes, to avoid issue #5911.
  def live_mainspace_articles_courses
    ArticlesCourses.where(course_id: @course_ids, tracked: true)
                   .joins(:article)
                   .where(articles: { namespace: Article::Namespaces::MAINSPACE, deleted: false })
  end

  # Deleted articles have no articles_courses records (see ArticleNamespacesManager),
  # so they are found through their timeslices (ACUWT for ACUWT courses, ACT
  # otherwise), which the purge keeps for deleted articles.
  def deleted_new_article_ids
    acuwt_ids = acuwt_course_ids
    (deleted_new_article_ids_from(ArticleCourseUserWikiTimeslice, acuwt_ids) +
      deleted_new_article_ids_from(ArticleCourseTimeslice, @course_ids - acuwt_ids)).uniq
  end

  # 'revision_count > 0' skips timeslices with only system revisions.
  def deleted_new_article_ids_from(timeslice_class, course_ids)
    return [] if course_ids.empty?

    new_article_ids = timeslice_class.where(course_id: course_ids, tracked: true,
                                            new_article: true)
                                     .where('revision_count > 0')
                                     .select(:article_id)
    Article.where(namespace: Article::Namespaces::MAINSPACE, deleted: true,
                  id: new_article_ids).pluck(:id)
  end

  # The SQL filter narrows the candidates down, so only those get their flags deserialized.
  def acuwt_course_ids
    Course.where(id: @course_ids).where('flags LIKE ?', '%use_acuwt%')
          .select(&:use_acuwt?).map(&:id)
  end
end
