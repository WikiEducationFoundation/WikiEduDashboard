# frozen_string_literal: true

#= Presenter for building, filtering, and paginating the editors list on a campaign's /users page
class CampaignUsersPresenter
  PER_PAGE = 25

  SORT_COLUMNS = {
    'username' => 'users.username',
    'revision_count' => 'courses_users.revision_count',
    'title' => 'courses.title',
    'course_title' => 'courses.title'
  }.freeze

  def initialize(courses_users:, courses:, page:, sort_column:, sort_direction:)
    @courses_users = courses_users
    @courses = courses
    @page = page
    @sort_column = sort_column
    @sort_direction = sort_direction
  end

  def program_options
    @program_options ||= @courses.order(:title).pluck(:title, :id)
  end

  def build_search_terms(filters)
    parts = []
    parts << "username: #{filters[:username_query]}" if filters[:username_query].present?
    parts << build_edit_count_term(filters[:edit_count_min], filters[:edit_count_max])
    parts << build_program_term(filters[:program])
    parts.compact.join(', ')
  end

  def filter_users(filters = {})
    scope = filter_by_username(@courses_users, filters[:username_query])
    scope = filter_by_edit_count(scope, filters[:edit_count_min], filters[:edit_count_max])
    scope = filter_by_program(scope, filters[:program])

    scope.order(users_order_clause).paginate(page: current_page, per_page: PER_PAGE)
  end

  private

  def current_page
    @page.to_i < 1 ? 1 : @page.to_i
  end

  def users_order_clause
    column = SORT_COLUMNS[@sort_column] || 'courses_users.revision_count'
    direction = @sort_direction.to_s.upcase == 'ASC' ? 'ASC' : 'DESC'
    order_clause = "#{column} #{direction}"
    order_clause += ', users.username ASC' unless column == 'users.username'
    Arel.sql(order_clause)
  end

  def build_edit_count_term(min, max)
    return nil if min.blank? && max.blank?
    "edit_count: #{min} - #{max}"
  end

  def build_program_term(program_ids)
    ids = normalize_program_ids(program_ids)
    return nil if ids.empty?

    titles = @courses.where(id: ids).order(:title).pluck(:title)
    return nil if titles.empty?

    "program: #{titles.join(', ')}"
  end

  def filter_by_username(scope, username_query)
    return scope if username_query.blank?

    q = ActiveRecord::Base.sanitize_sql_like(username_query.strip.downcase)
    scope.where('lower(users.username) LIKE ?', "%#{q}%")
  end

  def filter_by_edit_count(scope, min_str, max_str)
    min_val = parse_int(min_str)
    max_val = parse_int(max_str)
    apply_optional_range_filter(scope, 'courses_users.revision_count', min_val, max_val)
  end

  def filter_by_program(scope, program_ids)
    ids = normalize_program_ids(program_ids)
    return scope if ids.empty?

    scope.where(course_id: ids)
  end

  def normalize_program_ids(program_ids)
    Array(program_ids).filter_map { |id| parse_int(id) }
  end

  def apply_optional_range_filter(scope, column, min_val, max_val)
    if min_val && max_val
      scope.where("#{column} BETWEEN ? AND ?", min_val, max_val)
    elsif min_val
      scope.where("#{column} >= ?", min_val)
    elsif max_val
      scope.where("#{column} <= ?", max_val)
    else
      scope
    end
  end

  def parse_int(value)
    return nil if value.blank?
    return value if value.is_a?(Integer)

    Integer(value.to_s.strip, 10)
  rescue ArgumentError, TypeError
    nil
  end
end
