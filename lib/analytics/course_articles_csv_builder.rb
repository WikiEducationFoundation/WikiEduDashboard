# frozen_string_literal: true

require 'csv'

class CourseArticlesCsvBuilder
  include ArticleHelper

  def initialize(course)
    @course = course
    set_users
    set_articles_edited
    add_articles_without_timeslices if @course.finalized?
  end

  def generate_csv
    csv_data = [CSV_HEADERS]
    article_rows.each do |row|
      csv_data << row
    end
    CSV.generate { |csv| csv_data.each { |line| csv << line } }
  end

  def article_rows
    @articles_edited.values.map do |article_data|
      build_row(article_data)
    end
  end

  private

  def set_users
    @usernames = @course.users.pluck(:id, :username).to_h
  end

  # rubocop:disable Metrics/AbcSize
  def set_articles_edited
    @articles_edited = {}
    @course.scoped_article_timeslices.includes(article: :wiki).find_each do |timeslice|
      next unless valid_timeslice(timeslice)

      article_edits = @articles_edited[timeslice.article_id] || new_article_entry(timeslice)
      article_edits[:characters] += timeslice.character_sum
      article_edits[:revisions] += timeslice.revision_count
      article_edits[:references] += timeslice.references_count
      article_edits[:new_article] = true if timeslice.new_article
      article_edits[:usernames] += timeslice_user_ids(timeslice)
      @articles_edited[timeslice.article_id] = article_edits
    end
  end
  # rubocop:enable Metrics/AbcSize

  # ACUWT records have one user each, ACT records a list of them.
  def timeslice_user_ids(timeslice)
    @course.use_acuwt? ? [timeslice.user_id] : timeslice.user_ids
  end

  # Finalized courses keep timeslices only for deleted articles (which have no
  # articles_courses records), so the rows of the other articles come from
  # articles_courses, which has no edit count (left blank) and no records for articles
  # outside the tracked namespaces.
  def add_articles_without_timeslices
    @course.articles_courses.where(tracked: true).includes(article: :wiki).find_each do |ac|
      next unless ac.article
      next if @articles_edited.key?(ac.article_id)

      @articles_edited[ac.article_id] = new_article_entry(ac).merge(
        new_article: ac.new_article, characters: ac.character_sum, revisions: nil,
        references: ac.references_count, usernames: ac.user_ids
      )
    end
  end

  def new_article_entry(act)
    article = act.article
    {
      new_article: false,
      characters: 0,
      revisions: 0,
      references: 0,
      usernames: [],
      title: article.title,
      namespace: article.namespace,
      url: article.url,
      deleted: article.deleted,
      pageview_url: pageview_url(article),
      wiki_domain: article.wiki.domain,
      rating: article.rating
    }
  end

  CSV_HEADERS = %w[
    title
    rating
    namespace
    wiki
    usernames
    url
    edit_count
    characters_added
    references_added
    new
    deleted
    pageviews_link
  ].freeze

  # rubocop:disable Metrics/AbcSize
  def build_row(article_data)
    row = [article_data[:title]]
    row << article_data[:rating]
    row << article_data[:namespace]
    row << article_data[:wiki_domain]
    row << to_usernames(article_data[:usernames])
    row << article_data[:url]
    row << article_data[:revisions]
    row << article_data[:characters]
    row << article_data[:references]
    row << article_data[:new_article]
    row << article_data[:deleted]
    row << article_data[:pageview_url]
  end
  # rubocop:enable Metrics/AbcSize

  # If the Article record is missing or the timeslice is empty or it's untracked
  # then we don't want to take that timeslice into account for the report.
  def valid_timeslice(timeslice)
    timeslice.article && timeslice.revision_count.positive? && timeslice.tracked &&
      reported_namespace?(timeslice.article)
  end

  # Finalized courses only report articles in tracked namespaces, as their other rows come
  # from articles_courses
  def reported_namespace?(article)
    return true unless @course.finalized?
    tracked_namespace_pairs.include?([article.wiki_id, article.namespace])
  end

  def tracked_namespace_pairs
    @tracked_namespace_pairs ||=
      @course.tracked_namespaces.map { |wiki_ns| [wiki_ns[:wiki].id, wiki_ns[:namespace]] }
  end

  def to_usernames(user_ids)
    user_ids.uniq.map do |user_id|
      @usernames[user_id]
    end.join(', ')
  end

  # Example:
  # https://pageviews.toolforge.org/?project=en.wikipedia.org&platform=all-access&agent=user&redirects=0&start=2015-07-01&end=2017-01-16&pages=Mossack_Fonseca
  PAGEVIEWS_BASE_URL = 'https://pageviews.toolforge.org/?platform=all-access&agent=user'
  def pageview_url(article)
    PAGEVIEWS_BASE_URL + pageviews_range_param + pageview_article_params(article)
  end

  def pageview_article_params(article)
    "&project=#{article.wiki.domain}&pages=#{article.escaped_full_title}"
  end

  def pageviews_range_param
    # Pageviews tool expects YYYY-MM-DD date formats.
    # When a future end date is provided, the current date is used instead.
    @date_range ||= "&start=#{@course.start.strftime('%Y-%m-%d')}&end=2099-01-01"
  end
end
