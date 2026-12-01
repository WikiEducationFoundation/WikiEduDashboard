# frozen_string_literal: true

require_dependency "#{Rails.root}/lib/tag_manager"
require_dependency "#{Rails.root}/lib/article_utils"

#= Factory for handling the initial creation of a course
class CourseCreationManager
  attr_reader :wiki, :invalid_reason

  # rubocop:disable Metrics/ParameterLists
  def initialize(course_params, wiki_params, courses_wikis_params, scoping_methods,
                 initial_campaign_params, instructor_role_description, current_user, ta_support,
                 confidential: false)
    @scoping_methods = scoping_methods
    @ta_support = ta_support
    @course_params = course_params
    @wiki_params = wiki_params
    @courses_wikis_params = courses_wikis_params
    @initial_campaign_params = initial_campaign_params
    @role_description = instructor_role_description
    @instructor = current_user
    @confidential = confidential
    @overrides = {}
    set_wikis
    obfuscate_identity if @confidential
    set_slug
    set_scoping_methods
  end
  # rubocop:enable Metrics/ParameterLists

  def valid?
    if invalid_wiki?
      @invalid_reason = I18n.t('courses.error.invalid_language_or_project')
      return false
    elsif invalid_slug?
      @invalid_reason = I18n.t('courses.error.invalid_slug')
      return false
    elsif duplicate_slug?
      @invalid_reason = I18n.t('courses.error.duplicate_slug', slug: @slug)
      return false
    end
    true
  end

  def create
    # Returns the course object, either as an in-memory object if save fails,
    # or as a persisted object if save is successful.
    set_passcode
    set_course_type
    set_initial_campaign
    @course = save_course
    if @course.persisted?
      add_instructor_to_course
      add_tags_to_course
      # process_experiments
    end
    @course
  end

  private

  # Looks up the home wiki and the tracked wikis up front, so that an invalid
  # one fails validation before the course is saved.
  def set_wikis
    language = @wiki_params[:language].presence || Wiki.default_wiki.language
    project = @wiki_params[:project].presence || Wiki.default_wiki.project
    @wiki = find_wiki(language: language.downcase, project: project.downcase)
    @overrides[:home_wiki] = @wiki
    @tracked_wikis = (@courses_wikis_params[:wikis] || []).map do |wiki|
      find_wiki(language: wiki[:language], project: wiki[:project])
    end
  end

  def find_wiki(language:, project:)
    Wiki.get_or_create(language:, project:)
  rescue Wiki::InvalidWikiError
    nil
  end

  def set_slug
    slug =  @course_params[:school].strip.presence || ''
    slug += "/#{@course_params[:title].strip}" if @course_params[:title].present?
    slug += "_(#{@course_params[:term].strip})" if @course_params[:term].present?
    @slug = slug.tr(' ', '_')
    @overrides[:slug] = @slug
  end

  # Replaces the submitted title and school with obfuscated stand-ins, keeping
  # the real values for the admin-only record. Must run before #set_slug.
  def obfuscate_identity
    @identity = ObfuscateCourseIdentity.new(@identity&.original_params || @course_params)
    @course_params = @identity.course_params
  end

  # The course and its ConfidentialCourseDetail have to land together: a course
  # left with an obfuscated title and no detail record would read as
  # non-confidential, dropping the guards and losing the real values. Both
  # unique indexes (the detail sequence and the course slug) mean the same
  # collision, so either one re-rolls the sequence and retries.
  def save_course
    attempts = 0
    begin
      build_course_and_detail
    rescue ActiveRecord::RecordNotUnique
      raise unless @confidential && (attempts += 1) < ObfuscateCourseIdentity::MAX_ATTEMPTS
      obfuscate_identity
      set_slug
      retry
    end
  end

  def build_course_and_detail
    course = Course.new(@course_params.merge(@overrides))
    Course.transaction do
      next unless course.save
      ConfidentialCourseDetail.create!(course:, **@identity.detail_attributes) if @confidential
    end
    course
  end

  def invalid_wiki?
    @wiki&.id.nil? || @tracked_wikis.any? { |wiki| wiki&.id.nil? }
  end

  def invalid_slug?
    # A valid slug should contain some non-blank text, followed by a forward slash,
    # followed by some more non-blank text. At least two non-blank parts should hence be present.
    slug_parts = @slug.split('/')
    slug_parts.reject!(&:blank?)
    slug_parts.size <= 1
  end

  def duplicate_slug?
    Course.find_by(slug: @slug).present?
  end

  def set_passcode
    passcode = @course_params[:passcode].presence || initial_campaign_passcode
    @overrides[:passcode] = case passcode
                            when 'no-passcode' then ''
                            when nil then GeneratePasscode.call
                            else passcode
                            end
  end

  # Only campaign organizers receive a campaign's default passcode in the
  # course creator, so it is applied here for everyone else.
  def initial_campaign_passcode
    return unless Features.open_course_creation? && @initial_campaign_params.present?
    campaign = Campaign.find_by(id: @initial_campaign_params[:initial_campaign_id])
    campaign&.default_passcode.presence
  end

  def set_course_type
    return if @course_params[:type].present?
    @overrides[:type] = Features.default_course_type
  end

  def set_initial_campaign
    return unless Features.open_course_creation?

    @overrides[:campaigns] = if @initial_campaign_params.present?
                               [Campaign.find_by(
                                 id: @initial_campaign_params[:initial_campaign_id]
                               )]
                             else
                               [Campaign.default_campaign].compact
                             end
  end

  def add_instructor_to_course
    # Creating a course is analogous to self-enrollment; it is intentional on the
    # part of the user, so we associate the real name with the course.
    JoinCourse.new(user: @instructor,
                   course: @course,
                   role: CoursesUsers::Roles::INSTRUCTOR_ROLE,
                   real_name: @instructor.real_name,
                   role_description: @role_description)
    return unless @course.add_creator_as_editor?
    JoinCourse.new(user: @instructor, course: @course, role: CoursesUsers::Roles::STUDENT_ROLE)
  end

  def add_tags_to_course
    TagManager.new(@course).initial_tags(creator: @instructor, ta_support: @ta_support)
  end

  # def process_experiments

  # end

  def create_all_category(categories, source)
    categories.each do |category|
      title = category[:value][:title]
      depth = category[:value][:depth] || 0

      wiki_language = category[:value][:wiki][:language]
      wiki_project = category[:value][:wiki][:project]
      wiki = Wiki.get_or_create(language: wiki_language.downcase, project: wiki_project.downcase)

      name = ArticleUtils.format_article_title(title)
      category = Category.find_or_create_by(name:, depth:, wiki:, source:)
      @overrides[:categories] << category
    end
  end

  def set_scoping_methods
    return if @scoping_methods.nil? || @scoping_methods.empty?
    @overrides[:categories] = []

    add_categories_to_course @scoping_methods[:categories] if @scoping_methods[:categories]
    add_templates_to_course @scoping_methods[:templates] if @scoping_methods[:templates]
    add_page_pile_to_course @scoping_methods[:pagepile] if @scoping_methods[:pagepile]
    add_petscan_to_course @scoping_methods[:petscan] if @scoping_methods[:petscan]
  end

  def add_categories_to_course(category_params)
    create_all_category(category_params[:tracked], 'category')
  end

  def add_templates_to_course(template_params)
    create_all_category(template_params[:include], 'template')
  end

  def add_page_pile_to_course(pagepile_params)
    create_all_category(pagepile_params[:ids], 'pileid')
  end

  def add_petscan_to_course(petscan_params)
    create_all_category(petscan_params[:psids], 'psid')
  end
end
