# frozen_string_literal: true

require_dependency "#{Rails.root}/lib/word_count"
require_dependency "#{Rails.root}/lib/analytics/histogram_plotter"

#= Presenter for courses / campaign view
class CoursesPresenter
  attr_reader :current_user, :campaign_param

  def initialize(current_user:, campaign_param: nil, courses_list: nil, **options)
    @current_user = current_user
    @campaign_param = campaign_param
    @page = options[:page]
    @tag = options[:tag]
    @article_title = options[:article_title]
    @school = options[:school]
    @char_added_from = options[:char_added_from]
    @char_added_to = options[:char_added_to]
    @references_count_from = options[:references_count_from]
    @references_count_to = options[:references_count_to]
    @view_count_from = options[:view_count_from]
    @view_count_to = options[:view_count_to]
    @sort_column = options[:sort_column]
    @sort_direction = options[:sort_direction]
    @courses_list = courses_list || campaign_courses
  end

  MAX_COURSE_COUNT = 500
  def too_large?
    return false unless campaign
    return false if Features.wiki_ed?
    @course_count ||= campaign.courses.count
    @course_count > MAX_COURSE_COUNT
  end

  def campaign_courses
    return unless campaign
    # Those with campaign editing rights can see the private courses
    can_remove_course? ? campaign.courses : campaign.courses.nonprivate
  end

  def user_courses
    return unless current_user
    current_user.courses.current_and_future
  end

  def campaign
    @campaign ||= Campaign.find_by(slug: campaign_param)
  end

  def campaign_articles
    return tag_articles if @tag

    {
      articles_courses: paginated_articles_courses,
      courses: course_ids_and_slugs.index_by(&:id),
      articles: fetched_articles
    }
  end

  # Fetch course IDs associated with the campaign
  def campaigns_courses_ids
    @campaigns_courses_ids ||= CampaignsCourses.where(campaign_id: campaign.id).select(:course_id).pluck(:course_id) # rubocop:disable Layout/LineLength
  end

  # Load only needed course data, grouped by ID
  def course_ids_and_slugs
    @course_ids_and_slugs ||= Course.where(id: campaigns_courses_ids, private: false).select(:id,
                                                                                             :slug)
  end

  PER_PAGE = 25
  # Pages past this are not served: an OFFSET reads and discards every row
  # before it, and the CSV download already holds the whole list.
  MAX_ARTICLE_PAGE = 200
  MAX_LISTED_ARTICLES = MAX_ARTICLE_PAGE * PER_PAGE

  # Returns a scoped query for ranked articles_courses using a deferred join via RankedArticlesCoursesQuery # rubocop:disable Layout/LineLength
  def ranked_articles_query
    @ranked_articles_query ||= Query::RankedArticlesCoursesQuery.new(
      **ranked_articles_courses_query_params
    )
  end

  def articles_courses_scope
    ranked_articles_query.scope
  end

  def ranked_articles_courses_query_params
    base_query_params.merge(filter_query_params)
  end

  def base_query_params
    {
      courses: course_ids_and_slugs,
      per_page: PER_PAGE,
      offset:,
      too_many: too_many_articles?,
      sort_column: @sort_column,
      sort_direction: @sort_direction
    }
  end

  def filter_query_params
    {
      article_title: @article_title,
      char_added_from: @char_added_from,
      char_added_to: @char_added_to,
      references_count_from: @references_count_from,
      references_count_to: @references_count_to,
      view_count_from: @view_count_from,
      view_count_to: @view_count_to,
      school: @school
    }
  end

  # Fetch and index articles by ID for efficient lookup
  def fetched_articles
    return @fetched_articles unless @fetched_articles.nil?

    @fetched_articles = Article
                        .includes(:wiki)
                        .where(id: articles_courses_scope.map(&:article_id).uniq)
                        .select(:id, :title, :deleted, :wiki_id, :namespace, :average_views)
                        .index_by(&:id)
  end

  ARTICLE_RANGE_FILTERS = {
    'char_added' => %i[char_added_from char_added_to],
    'references' => %i[references_count_from references_count_to],
    'views' => %i[view_count_from view_count_to]
  }.freeze

  def article_search_terms
    parts = []
    parts << "title: #{@article_title}" if @article_title.present?
    schools = Array(@school).reject(&:blank?)
    parts << "school: #{schools.join(', ')}" if schools.any?

    ARTICLE_RANGE_FILTERS.each do |label, (min_key, max_key)|
      min_val = filter_query_params[min_key]
      max_val = filter_query_params[max_key]
      parts << "#{label}: #{min_val} - #{max_val}" if min_val.present? || max_val.present?
    end

    parts.join(', ')
  end

  def article_filters_present?
    filter_query_params.values.any? do |v|
      v.is_a?(Array) ? v.any?(&:present?) : v.present?
    end
  end

  def article_sort_class(column, default_order = 'desc')
    if @sort_column.blank?
      column == 'char_added' ? default_order : ''
    elsif @sort_column == column
      @sort_direction.to_s.downcase
    else
      ''
    end
  end

  # Create paginated collection for articles_courses data
  def paginated_articles_courses
    total = listed_count(
      article_filters_present? ? ranked_articles_query.total_count : campaign_articles_count
    )
    WillPaginate::Collection.create(current_page, PER_PAGE, total) do |pager|
      pager.replace(articles_courses_scope)
    end
  end

  # The last page that is served lists the end of what is served, not of
  # the articles; the view says so and points to the CSV.
  def articles_list_truncated?
    return false if current_page < MAX_ARTICLE_PAGE
    (@tag ? tag_articles_count : campaign_articles_count) > MAX_LISTED_ARTICLES
  end

  # Current page number with fallback to 1
  def current_page
    @page.to_i < 1 ? 1 : @page.to_i
  end

  # Calculate offset for pagination
  def offset
    (current_page - 1) * PER_PAGE
  end

  # If there are too many articles, rendering a page of them can take a very long time.
  ARTICLE_LIMIT = 50000
  def too_many_articles?
    @too_many ||= campaign_articles_count > ARTICLE_LIMIT
  end

  # Counted over the courses the listing shows, so private courses do not
  # add pages. Cached for a day: it only moves when a course updates, and
  # a crawler spreads its requests over every campaign.
  def campaign_articles_count
    @campaign_articles_count ||= Rails.cache.fetch(campaign.articles_count_cache_key,
                                                   expires_in: 1.day) do
      ArticlesCourses.where(course_id: course_ids_and_slugs.map(&:id), tracked: true).count
    end
  end

  def tag_articles
    tag_articles_scope.paginate(page: current_page, per_page: PER_PAGE,
                                total_entries: listed_count(tag_articles_count))
  end

  def tag_articles_scope
    ArticlesCourses.tracked.includes(article: :wiki)
                   .includes(:course).where(courses: { private: false })
                   .where(course: @courses_list)
  end

  def tag_articles_count
    @tag_articles_count ||= tag_articles_scope.count
  end

  def listed_count(count)
    [count, MAX_LISTED_ARTICLES].min
  end

  def can_remove_course?
    # The remove [from campaign] buttons are not applicable to the tagged_courses view
    return false if @tag
    @can_remove ||= current_user&.admin? || campaign_organizer?
  end

  alias can_delete_course? can_remove_course?

  def campaign_organizer?
    return false unless campaign
    return @campaign_organizer if @campaign_organizer_set
    @campaign_organizer_set = true
    @campaign_organizer ||= campaign.organizers.include?(current_user)
  end

  def courses
    @courses_list
  end

  def course_count
    @course_count ||= courses.count
  end

  def active_courses
    courses.current_and_future
  end

  def search_courses(q)
    scope = courses.joins(:instructors).includes(:instructors)
    scope = scope.left_joins(:confidential_course_detail) if admin_search?
    scope.where(search_conditions, q: "%#{q}%").distinct.paginate(page: @page, per_page: 25)
  end

  # A privacy-mode course's real title and institution live in
  # ConfidentialCourseDetail, not on the course, so an ordinary search cannot
  # match them — which is the point. Admins do need to find a course by its real
  # name, so their search reaches into the detail record as well.
  def admin_search?
    @current_user&.admin? || false
  end

  def search_conditions
    conditions = 'lower(title) like :q OR lower(school) like :q ' \
                 'OR lower(term) like :q OR lower(username) like :q'
    return conditions unless admin_search?
    conditions + ' OR lower(confidential_course_details.real_title) like :q' \
                 ' OR lower(confidential_course_details.real_school) like :q'
  end

  def school_options
    courses.where.not(school: [nil, '']).group(:school).order(:school).pluck(:school)
  end

  def courses_by_recent_edits
    order = if @sort_column.present? && @sort_direction.present?
              "#{@sort_column} #{@sort_direction.upcase}, title ASC"
            else
              'recent_revision_count DESC, title ASC'
            end
    courses.order(order).paginate(page: @page, per_page: 25)
  end

  def active_courses_by_recent_edits
    active_courses.order('recent_revision_count DESC, title').limit(100)
  end

  COURSE_SUMS_SQL = 'SUM(character_sum), ' \
                    'SUM(article_count), ' \
                    'SUM(new_article_count), ' \
                    'SUM(view_sum), ' \
                    'SUM(user_count), ' \
                    'SUM(courses.references_count), ' \
                    'SUM(uploads_in_use_count), ' \
                    'SUM(upload_usages_count), ' \
                    'SUM(trained_count), ' \
                    'SUM(upload_count), ' \
                    'COUNT(*)'
  def course_sums
    @course_sums ||= if campaign
                       Rails.cache.fetch(campaign.course_sums_cache_key, expires_in: 1.day) do
                         aggregated_courses.pick(Arel.sql(COURSE_SUMS_SQL))
                       end
                     else
                       aggregated_courses.pick(Arel.sql(COURSE_SUMS_SQL))
                     end
  end

  # Totals over every course this viewer can see, for the header stats on the
  # home page and campaign edit page. Organizers see private courses in the
  # list there, so for them these include private courses too. They aren't
  # cached, because course_sums is cached per campaign and shown to viewers
  # who can't see private courses.
  def visible_totals
    @visible_totals ||= CourseTotals.new(*courses.pick(Arel.sql(COURSE_SUMS_SQL)).map(&:to_i))
  end

  # Campaign aggregates are cached under the campaign and shown to every
  # viewer, so they leave out private courses whoever fills the cache.
  def aggregated_courses
    campaign ? campaign.courses.nonprivate : courses
  end

  def word_count
    @word_count ||= WordCount.from_characters(course_sums[0] || 0)
  end

  def article_count
    course_sums[1] || 0
  end

  def new_article_count
    course_sums[2] || 0
  end

  def view_sum
    course_sums[3] || 0
  end

  def user_count
    course_sums[4] || 0
  end

  def references_count
    course_sums[5] || 0
  end

  def uploads_in_use_count
    course_sums[6] || 0
  end

  def upload_usage_count
    course_sums[7] || 0
  end

  def trained_count
    course_sums[8] || 0
  end

  def upload_count
    course_sums[9] || 0
  end

  def courses_count
    course_sums[10] || 0
  end

  def course_string_prefix
    campaign&.course_string_prefix || Features.default_course_string_prefix
  end

  # Nil when there are no students, which pages show as "—".
  def trained_percent
    return if user_count.zero?
    100 * trained_count.to_f / user_count
  end

  def wikidata_stats
    return combined_wikidata_stats unless campaign

    Rails.cache.fetch("#{campaign.slug}-wikidata_stats", expires_in: 3.hours) do
      combined_wikidata_stats
    end
  end

  def combined_wikidata_stats
    @stats ||= aggregated_courses.includes(:course_stat).where.not(course_stat: nil)
                                 .filter_map do |course|
      course.course_stat&.stats_hash&.[]('www.wikidata.org')
    end

    { 'www.wikidata.org' => @stats.inject { |a, b| a.merge(b) { |_, x, y| x + y } } }
  end

  def creation_date
    I18n.l campaign.created_at.to_date
  end
end
