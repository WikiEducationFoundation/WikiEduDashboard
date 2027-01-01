# frozen_string_literal: true

# Edit counts that only article course timeslices hold, used by the course,
# campaign and system CSVs.
module TimesliceEditCounts
  NAMESPACES = [
    Article::Namespaces::MAINSPACE,
    Article::Namespaces::TALK,
    Article::Namespaces::USER
  ].freeze

  # Returns { namespace => edits } for the course's scoped articles.
  def self.by_namespace(course)
    course.scoped_article_timeslices
          .where(tracked: true)
          .joins(:article)
          .where(articles: { namespace: NAMESPACES, deleted: false })
          .group('articles.namespace')
          .sum(:revision_count)
  end

  # Returns { [course_id, namespace] => edits }, counting only scoped articles for
  # article scoped courses, like by_namespace. Resolving each course's scope is too slow
  # for batches (some categories hold a million titles), so scoped articles are taken
  # from articles_courses instead, which only has rows for them. This can differ from
  # by_namespace when the scope changed after the course's last update, or for scoped
  # articles that moved out of the tracked namespaces.
  # Each course's edits are read from its own article timeslice table: ACUWT for
  # ACUWT courses, ACT otherwise.
  def self.by_course_and_namespace(course_ids)
    acuwt_ids = acuwt_course_ids(course_ids)
    edits_from(ArticleCourseUserWikiTimeslice, acuwt_ids)
      .merge(edits_from(ArticleCourseTimeslice, course_ids - acuwt_ids))
  end

  # Returns { wiki_id => edits } for the course's scoped articles.
  def self.by_wiki(course)
    course.scoped_article_timeslices
          .where(tracked: true)
          .joins(:article)
          .where(articles: { deleted: false })
          .group('articles.wiki_id')
          .sum(:revision_count)
  end

  ARTICLE_SCOPED_TYPES = %w[ArticleScopedProgram VisitingScholarship].freeze

  # Article scoping comes from the course type or the article_scoped flag. The SQL
  # filter narrows the candidates down, so only those get their flags deserialized.
  def self.article_scoped_course_ids(course_ids)
    Course.where(id: course_ids)
          .where('type IN (?) OR flags LIKE ?', ARTICLE_SCOPED_TYPES, '%article_scoped%')
          .select(&:only_scoped_articles_course?)
          .map(&:id)
  end
  private_class_method :article_scoped_course_ids

  # The SQL filter narrows the candidates down, so only those get their flags deserialized.
  def self.acuwt_course_ids(course_ids)
    Course.where(id: course_ids).where('flags LIKE ?', '%use_acuwt%')
          .select(&:use_acuwt?).map(&:id)
  end
  private_class_method :acuwt_course_ids

  def self.edits_from(timeslice_class, course_ids)
    scoped_ids = article_scoped_course_ids(course_ids)
    edits_by_course_and_namespace(timeslice_class, course_ids - scoped_ids)
      .merge(edits_by_course_and_namespace(timeslice_class, scoped_ids,
                                           only_articles_courses: true))
  end
  private_class_method :edits_from

  def self.articles_courses_join(table)
    <<~SQL.squish
      INNER JOIN articles_courses
        ON articles_courses.course_id = #{table}.course_id
        AND articles_courses.article_id = #{table}.article_id
    SQL
  end
  private_class_method :articles_courses_join

  def self.edits_by_course_and_namespace(timeslice_class, course_ids,
                                         only_articles_courses: false)
    return {} if course_ids.empty?

    table = timeslice_class.table_name
    timeslices = timeslice_class.where(tracked: true, course_id: course_ids)
    timeslices = timeslices.joins(articles_courses_join(table)) if only_articles_courses
    timeslices.joins(:article)
              .where(articles: { namespace: NAMESPACES, deleted: false })
              .group("#{table}.course_id", 'articles.namespace')
              .sum(:revision_count)
  end
  private_class_method :edits_by_course_and_namespace
end
