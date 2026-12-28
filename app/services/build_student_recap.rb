# frozen_string_literal: true

#= Builds a bounded, preview-only post-course impact snapshot for one student
class BuildStudentRecap
  WORDS_CUTOFF = TermRecapMailer::WORDS_PER_STUDENT_CUTOFF

  attr_reader :recap, :ineligibility_reasons

  def initialize(course:, user:)
    @course = course
    @user = user
    @ineligibility_reasons = []
    @recap = {}
    build
  end

  def eligible?
    @ineligibility_reasons.empty?
  end

  private

  def build
    live_rows, deleted_count = partition_student_articles
    @ineligibility_reasons = collect_ineligibility_reasons(live_rows)
    @recap = build_snapshot(live_rows, deleted_count)
  end

  def collect_ineligibility_reasons(live_rows)
    reasons = []
    reasons << :private_course if @course.private?
    reasons << :withdrawn_course if @course.withdrawn?
    reasons << :course_not_ended unless course_ended?
    reasons << :missing_email if @user.email.blank?
    reasons.concat(contribution_reasons(live_rows))
    reasons
  end

  def contribution_reasons(live_rows)
    return [:not_student_in_course] unless student_enrollment

    reasons = []
    reasons << :below_word_threshold if words_added < WORDS_CUTOFF
    reasons << :no_live_articles if live_rows.empty?
    reasons
  end

  def course_ended?
    @course.end.present? && @course.end <= Time.zone.now
  end

  def student_enrollment
    return @student_enrollment if defined?(@student_enrollment)

    @student_enrollment = if @course.persisted? && @user.persisted?
                            CoursesUsers.find_by(course_id: @course.id, user_id: @user.id,
                                                 role: CoursesUsers::Roles::STUDENT_ROLE)
                          end
  end

  def words_added
    return 0 unless student_enrollment

    WordCount.from_characters(student_enrollment.character_sum_ms)
  end

  def partition_student_articles
    return [[], 0] unless @course.persisted? && @user.persisted?

    rows = ArticlesCourses.search_by_course_and_user(@course, @user.id)
                          .tracked.includes(article: :wiki)
    live = rows.reject { |ac| ac.article.nil? || ac.article.deleted? }
    [live, rows.size - live.size]
  end

  def build_snapshot(live_rows, deleted_count)
    {
      course: { title: @course.title, slug: @course.slug,
                start_date: @course.start&.to_date, end_date: @course.end&.to_date },
      student: { username: @user.username,
                 greeting_name: @user.real_name.presence || @user.username },
      metrics: build_metrics(live_rows, deleted_count),
      articles: live_rows.map { |ac| serialize_article(ac) },
      context: { deleted_article_count: deleted_count,
                 enrolled_in_later_course: enrolled_in_later_course?,
                 eligible: @ineligibility_reasons.empty?,
                 ineligibility_reasons: @ineligibility_reasons }
    }
  end

  def build_metrics(live_rows, deleted_count)
    {
      words_added:,
      references_added: student_enrollment&.references_count || 0,
      revisions_count: student_enrollment&.revision_count || 0,
      live_article_count: live_rows.size,
      new_article_count: live_rows.count(&:new_article),
      total_course_period_views: live_rows.sum(&:view_count),
      deleted_article_count: deleted_count
    }
  end

  def serialize_article(articles_course)
    article = articles_course.article
    {
      title: article.full_title, url: article.url,
      permalink_url: permalink_url(article), diff_url: articles_course.cumulative_diff_url,
      new_article: articles_course.new_article, course_period_views: articles_course.view_count
    }
  end

  def permalink_url(article)
    return article.url unless article.mw_page_id && article.wiki

    "#{article.wiki.base_url.chomp('/')}/wiki/?curid=#{article.mw_page_id}"
  end

  def enrolled_in_later_course?
    return false unless @course.persisted? && @user.persisted? && @course.end

    CoursesUsers.joins(:course)
                .where(user_id: @user.id, role: CoursesUsers::Roles::STUDENT_ROLE)
                .where.not(course_id: @course.id)
                .where('courses.end > ?', @course.end).exists?
  end
end
