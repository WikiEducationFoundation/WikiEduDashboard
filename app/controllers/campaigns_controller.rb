# frozen_string_literal: true

require_dependency "#{Rails.root}/lib/analytics/ores_diff_csv_builder"

#= Controller for campaign data
class CampaignsController < ApplicationController
  layout 'admin', only: %i[index create]
  before_action :set_page, only: %i[programs articles users]
  before_action :set_sort, only: %i[programs articles users]
  before_action :set_campaign, only: %i[overview programs articles users edit
                                        update destroy add_organizer remove_organizer
                                        remove_course ores_plot
                                        alerts active_courses refresh_stats]
  before_action :require_create_permissions, only: [:create]
  before_action :require_write_permissions, only: %i[update destroy add_organizer
                                                     remove_organizer remove_course edit
                                                     refresh_stats]

  DETAILS_FIELDS = %w[title start end].freeze
  CAMPAIGNS_PER_PAGE = 25

  def index
    @campaign = Campaign.new
    respond_to do |format|
      format.html
      format.json { paginate_campaigns }
    end
  end

  def show
    @campaign = if params[:slug] == 'current'
                  Campaign.default_campaign
                elsif params[:slug]
                  Campaign.find_by(slug: params[:slug])
                end
    respond_to do |format|
      format.json do
        set_presenter
        @editable = current_user&.admin? || user_is_organizer?
      end
    end
  end

  def new
    redirect_to campaigns_path(create: true)
  end

  def create
    overrides = {}
    if campaign_params[:default_passcode] == 'custom'
      overrides[:default_passcode] = params[:campaign][:custom_default_passcode]
    end
    @campaign = Campaign.create campaign_params.merge(overrides)

    if @campaign.valid?
      add_organizer_to_campaign(current_user)
      redirect_to overview_campaign_path(@campaign.slug)
    else
      @campaigns = Campaign.all
      render :index
    end
  end

  def overview
    set_presenter
    @editable = current_user&.admin? || user_is_organizer?
    # @is_admin = current_user@.admin?
  end

  def articles
    respond_to do |format|
      format.html do
        set_page
        reject_deep_page
        set_presenter
        # If there are more edited articles than the limit, we disable the feed of campaign articles
        if @presenter.too_many_articles?
          @too_many_message = t('campaign.too_many_articles')
          render 'too_many_articles'
          return
        end
      end
      format.json do
        set_campaign
        render json: { campaign: @campaign.slug, articles: @campaign.articles_to_json }
      end
    end
  end

  def users
    respond_to do |format|
      format.html { render_campaign_users }

      format.json do
        set_campaign
        render json: { campaign: @campaign.slug, users: @campaign.users_to_json }
      end
    end
  end

  def assignments
    set_campaign
    render json: { campaign: @campaign.slug, assignments: @campaign.assignments_to_json }
  end

  def current_alerts
    @campaign = Campaign.default_campaign

    respond_to do |format|
      format.html { render :alerts }
      format.json { render :alerts }
    end
  end

  def alerts
    respond_to do |format|
      format.html { render }
      format.json do
        @campaign = Campaign.find_by(slug: params[:slug]) if params[:slug]
      end
    end
  end

  def edit
    set_presenter
  end

  def programs
    set_page
    set_sort
    set_presenter
    filters = extract_program_filters

    if filters.values.any?(&:present?)
      presenter = programs_presenter
      @search_terms = presenter.build_search_terms(filters)
      @results = presenter.filter_courses(filters)
    elsif params[:courses_query].present?
      @search_terms = params[:courses_query]
      @results = @presenter.search_courses(@search_terms)
    end
  end

  def ores_plot
    set_presenter
  end

  def update
    if @campaign.update(campaign_params)
      flash[:notice] = t('campaign.campaign_updated')
      redirect_to overview_campaign_path(@campaign.slug)
    else
      set_presenter
      @editable = true
      # If one of the Details fields was invalid, passing instance variable
      # used to show the Details form in 'edit mode'
      @open_details = (@campaign.errors.messages.keys & DETAILS_FIELDS).empty?
      render :edit
    end
  end

  def destroy
    @campaign.destroy
    flash[:notice] = t('campaign.campaign_deleted', title: @campaign.title)
    redirect_to campaigns_path
  end

  def add_organizer
    user = User.find_by(username: params[:username])

    if user.nil?
      flash[:error] = I18n.t('courses.error.user_exists', username: params[:username])
    else
      add_organizer_to_campaign(user)
      flash[:notice] = t('campaign.organizer_added', user: params[:username],
                                                     title: @campaign.title)
    end

    redirect_to overview_campaign_path(@campaign.slug)
  end

  def remove_organizer
    organizer = CampaignsUsers.find_by(user_id: params[:id],
                                       campaign: @campaign,
                                       role: CampaignsUsers::Roles::ORGANIZER_ROLE)
    unless organizer.nil?
      flash[:notice] = t('campaign.organizer_removed', user: organizer.user.username,
                                                       title: @campaign.title)
      organizer.destroy
    end

    redirect_to overview_campaign_path(@campaign.slug)
  end

  def remove_course
    campaigns_course = CampaignsCourses.find_by(course_id: params[:course_id],
                                                campaign_id: @campaign.id)
    result = campaigns_course&.destroy
    message = result ? 'campaign.course_removed' : 'campaign.course_already_removed'
    flash[:notice] = t(message, title: params[:course_title],
                                campaign_title: @campaign.title)
    redirect_to programs_campaign_path(@campaign.slug)
  end

  def active_courses
    presenter = CoursesPresenter.new(
      current_user:,
      campaign_param: @campaign.slug
    )
    @courses = presenter.active_courses_by_recent_edits
  end

  def statistics
    user_only = params[:user_only]
    newest = params[:newest]
    @campaigns = if user_only == 'true'
                   current_user&.campaigns || Campaign.none
                 else
                   Campaign.all.order(created_at: :desc)
                 end
    @campaigns = @campaigns.limit(10) if newest == 'true'
    render user_only == 'true' ? 'user_statistics' : 'statistics'
  end

  def featured_campaigns
    setting = Setting.find_or_create_by(key: 'featured_campaigns')
    campaign_slugs = setting.value['campaign_slugs'] ||= []
    featured_campaigns = Campaign.where(slug: campaign_slugs).pluck(:slug,
                                                                    :title).map do |slug, title|
      { slug:, title: }
    end
    render json: { featured_campaigns: }
  end

  def current_term
    redirect_to "/campaigns/#{Campaign.default_campaign.slug}/#{params[:subpage]}"
  end

  def refresh_stats
    @campaign.clear_course_sums_cache
    @campaign.clear_articles_count_cache

    flash[:notice] = t('campaign.refresh_campaign_stats')
    redirect_to overview_campaign_path(@campaign.slug)
  end

  private

  def extract_program_filters
    params.slice(:title_query, :creation_start, :creation_end,
                 :start_date_start, :start_date_end,
                 :school, :revisions_min, :revisions_max,
                 :word_count_min, :word_count_max,
                 :references_min, :references_max,
                 :views_min, :views_max,
                 :users_min, :users_max)
  end

  def programs_presenter
    CampaignProgramsPresenter.new(
      courses: @presenter.courses,
      page: @page,
      sort_column: @sort_column,
      sort_direction: @sort_direction
    )
  end

  def render_campaign_users
    set_presenter
    if @presenter.too_large?
      @too_many_message = t('campaign.too_large')
      render 'too_many_articles'
      return
    end

    @users_presenter = campaign_users_presenter
    filters = extract_user_filters
    @search_terms = @users_presenter.build_search_terms(filters)
    @courses_users = @users_presenter.filter_users(filters)
  end

  def extract_user_filters
    params.slice(:username_query, :edit_count_min, :edit_count_max, :program)
  end

  def campaign_users_presenter
    nonprivate_courses = @campaign.nonprivate_courses
    courses_users = CoursesUsers.where(
      course: nonprivate_courses, role: CoursesUsers::Roles::STUDENT_ROLE
    ).eager_load(:user, :course)

    CampaignUsersPresenter.new(
      courses_users:,
      courses: nonprivate_courses,
      page: @page,
      sort_column: @sort_column,
      sort_direction: @sort_direction
    )
  end

  def require_create_permissions
    require_signed_in
    require_admin_permissions unless Features.open_course_creation?
  end

  def require_write_permissions
    return if current_user&.admin? || user_is_organizer?

    exception = ActionController::InvalidAuthenticityToken.new('Unauthorized')
    raise exception
  end

  def set_campaign
    @campaign = Campaign.find_by(slug: params[:slug])
    return if @campaign
    raise ActionController::RoutingError.new('Not Found'), 'Campaign does not exist'
  end

  def set_page
    @page = params[:page]&.to_i
    @page = nil unless @page&.positive?
  end

  # Before the presenter, so a rejected page never counts the articles.
  def reject_deep_page
    return unless @page && @page > CoursesPresenter::MAX_ARTICLE_PAGE
    raise ActionController::RoutingError, 'Not Found'
  end

  def set_sort
    default_direction = 'DESC'
    @sort_column = params[:sort] || default_sort_column
    @sort_direction = params[:direction] || default_direction

    valid_columns = %w[title school recent_revision_count character_sum
                       average_word_count references_count view_sum
                       user_count trained_count created_at start
                       char_added references views lang_project course_title
                       username revision_count]

    @sort_column = default_sort_column unless valid_columns.include?(@sort_column)
    @sort_direction = default_direction unless %w[ASC DESC].include?(@sort_direction.upcase)
  end

  def default_sort_column
    case action_name
    when 'articles'
      'char_added'
    when 'users'
      'revision_count'
    else
      'recent_revision_count'
    end
  end

  def set_presenter
    @presenter = CoursesPresenter.new(
      current_user:,
      campaign_param: @campaign.slug,
      page: @page,
      sort_column: @sort_column,
      sort_direction: @sort_direction,
      article_title: params[:title],
      school: params[:school],
      char_added_from: params[:char_added_from],
      char_added_to: params[:char_added_to],
      references_count_from: params[:references_count_from],
      references_count_to: params[:references_count_to],
      view_count_from: params[:view_count_from],
      view_count_to: params[:view_count_to]
    )
  end

  def add_organizer_to_campaign(user)
    CampaignsUsers.create(user:,
                          campaign: @campaign,
                          role: CampaignsUsers::Roles::ORGANIZER_ROLE)
  end

  def user_is_organizer?
    return false unless current_user
    @campaign.campaigns_users.where(user_id: current_user.id,
                                    role: CampaignsUsers::Roles::ORGANIZER_ROLE).any?
  end

  def csv_params
    params.permit(:slug, :course)
  end

  def campaign_params
    params.require(:campaign)
          .permit(:slug, :description, :template_description, :title, :start, :end,
                  :default_course_type, :default_passcode)
  end

  def paginate_campaigns
    @page = [params[:page].to_i, 1].max
    query = campaign_search_query
    @total_count = query.count
    @total_pages = (@total_count.to_f / CAMPAIGNS_PER_PAGE).ceil
    @campaigns = query.offset((@page - 1) * CAMPAIGNS_PER_PAGE).limit(CAMPAIGNS_PER_PAGE)
  end

  def campaign_search_query
    query = Campaign.all.order(created_at: :desc)
    return query if params[:search].blank?

    escaped_search = Campaign.sanitize_sql_like(params[:search].downcase)
    query.where('lower(title) LIKE ?', "%#{escaped_search}%")
  end
end
