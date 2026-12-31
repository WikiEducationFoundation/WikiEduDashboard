# frozen_string_literal: true
# == Schema Information
#
# Table name: courses
#
#  id                    :integer          not null, primary key
#  title                 :string(255)
#  created_at            :datetime
#  updated_at            :datetime
#  start                 :datetime
#  end                   :datetime
#  school                :string(255)
#  term                  :string(255)
#  character_sum         :integer          default(0)
#  view_sum              :bigint           default(0)
#  user_count            :integer          default(0)
#  article_count         :integer          default(0)
#  revision_count        :integer          default(0)
#  slug                  :string(255)
#  subject               :string(255)
#  expected_students     :integer
#  description           :text(65535)
#  submitted             :boolean          default(FALSE)
#  passcode              :string(255)
#  timeline_start        :datetime
#  timeline_end          :datetime
#  day_exceptions        :string(2000)     default("")
#  weekdays              :string(255)      default("0000000")
#  new_article_count     :integer          default(0)
#  no_day_exceptions     :boolean          default(FALSE)
#  trained_count         :integer          default(0)
#  cloned_status         :integer
#  type                  :string(255)      default("ClassroomProgramCourse")
#  upload_count          :integer          default(0)
#  uploads_in_use_count  :integer          default(0)
#  upload_usages_count   :integer          default(0)
#  syllabus_file_name    :string(255)
#  syllabus_content_type :string(255)
#  syllabus_file_size    :bigint
#  syllabus_updated_at   :datetime
#  home_wiki_id          :integer
#  recent_revision_count :integer          default(0)
#  needs_update          :boolean          default(FALSE)
#  chatroom_id           :string(255)
#  flags                 :text(65535)
#  level                 :string(255)
#  private               :boolean          default(FALSE)
#  withdrawn             :boolean          default(FALSE)
#  references_count      :integer          default(0)
#  grant_id              :string(255)
#

require_dependency "#{Rails.root}/lib/course_cache_manager"
require_dependency "#{Rails.root}/lib/course_training_progress_manager"
require_dependency "#{Rails.root}/lib/trained_students_manager"
require_dependency "#{Rails.root}/lib/word_count"
require_dependency "#{Rails.root}/lib/course_meetings_manager"
require_dependency "#{Rails.root}/lib/experiments/opt_in_experiment"

#= Course model
class Course < ApplicationRecord
  before_save :clear_declined_if_submitted

  ######################
  # Users for a course #
  ######################
  has_many :courses_users, class_name: 'CoursesUsers', dependent: :destroy
  has_many :users, -> { distinct }, through: :courses_users
  has_many :students, -> { where('courses_users.role = 0') },
           through: :courses_users, source: :user
  has_many :nonstudents, -> { where('courses_users.role > 0') },
           through: :courses_users, source: :user
  has_many :instructors, -> { where('courses_users.role = 1') },
           through: :courses_users, source: :user
  has_many :volunteers, -> { where('courses_users.role > 1') },
           through: :courses_users, source: :user
  has_many :staff, -> { where('courses_users.role = 4') },
           through: :courses_users, source: :user
  has_many :survey_notifications, dependent: :destroy
  has_many :requested_accounts, dependent: :destroy
  has_many :tickets,
           class_name: 'TicketDispenser::Ticket',
           foreign_key: 'project_id',
           dependent: :destroy
  has_one :course_stat, class_name: 'CourseStat', dependent: :destroy
  # Not destroyed with the course: see #retire_confidential_course_detail.
  has_one :confidential_course_detail, dependent: nil
  has_many :retention_stats, dependent: :destroy
  has_one :course_application_form, dependent: :destroy
  has_many :course_applications, dependent: :destroy

  #########################
  # Activity by the users #
  #########################
  has_many(:uploads, lambda do |course|
    where('uploaded_at >= ?', course.start).where('uploaded_at <= ?', course.end)
  end, through: :students)

  has_many :articles_courses, class_name: 'ArticlesCourses', dependent: :destroy
  has_many :articles, through: :articles_courses
  has_many :assignments, dependent: :destroy

  has_many :categories_courses, class_name: 'CategoriesCourses', dependent: :destroy
  has_many :categories, through: :categories_courses

  has_many :alerts
  has_many :public_alerts, -> { nonprivate }, class_name: 'Alert'

  ############
  # Metadata #
  ############
  belongs_to :home_wiki, class_name: 'Wiki'

  has_many :campaigns_courses, class_name: 'CampaignsCourses', dependent: :destroy
  has_many :campaigns, through: :campaigns_courses

  has_many :tags, dependent: :destroy

  has_many :courses_wikis, class_name: 'CoursesWikis', dependent: :destroy
  has_many :wikis, through: :courses_wikis

  has_many :course_wiki_namespaces, class_name: 'CourseWikiNamespaces', through: :courses_wikis

  # Timeslices are intentionally NOT dependent: :destroy. They can number in the
  # millions for large courses, so deleting them through the destroy cascade (one
  # instantiated record at a time) is prohibitively slow. DeleteCourseWorker
  # deletes them in batches via TimesliceCleaner#delete_all_timeslices_for_course
  # before destroying the course.
  has_many :article_course_timeslices
  has_many :course_user_wiki_timeslices
  has_many :course_wiki_timeslices
  has_many :article_course_user_wiki_timeslices

  has_many :sandboxes, lambda {
    distinct.sandbox
  }, source: :article, through: :article_course_user_wiki_timeslices

  serialize :flags, type: Hash

  module ClonedStatus
    NOT_A_CLONE = 0
    # PENDING is the initial cloned record, where the cloning process was
    # initiated, but not completed.
    PENDING = 1
    COMPLETED = 2
    # Made by CopyCourseController; set up by whoever copied it.
    COPIED = 3
  end

  ##########
  # Scopes #
  ##########

  scope :nonprivate, -> { where(private: false) }
  # Legacy courses are ones that are imported from the EducationProgram
  # MediaWiki extension, not created within the dashboard via the wizard.
  scope :legacy, -> { where(type: 'LegacyCourse') }

  def self.submitted_but_unapproved
    Course.includes(:campaigns).where(campaigns: { id: nil })
          .where(submitted: true).references(:campaigns)
          .order('timeline_start')
  end

  def self.unsubmitted
    Course.includes(:campaigns).where(campaigns: { id: nil })
          .where(submitted: false).references(:campaigns)
  end

  # Complement of .unsubmitted: live courses either have submitted=true or belong to a campaign.
  scope :submitted_or_in_campaign, lambda {
    where(submitted: true).or(where(id: CampaignsCourses.select(:course_id)))
  }

  # Courses visible on a user's profile: excludes private courses, and hides
  # unsubmitted drafts unless the viewer is an admin or the profile owner.
  def self.visible_on_profile(user:, viewer:)
    return nonprivate if viewer&.admin? || viewer == user

    nonprivate.submitted_or_in_campaign
  end

  def self.classroom_program_students
    nonprivate
      .where(type: 'ClassroomProgramCourse', withdrawn: false)
      .joins(:campaigns)
      .distinct
      .includes(:students)
  end

  def self.classroom_program_students_and_instructors
    nonprivate
      .where(type: 'ClassroomProgramCourse', withdrawn: false)
      .joins(:campaigns)
      .distinct
      .includes(:students, :instructors)
  end

  def self.fellows_cohort_students
    nonprivate
      .where(type: 'FellowsCohort', withdrawn: false)
      .joins(:campaigns)
      .distinct
      .includes(:students)
  end

  def self.fellows_cohort_students_and_instructors
    nonprivate
      .where(type: 'FellowsCohort', withdrawn: false)
      .joins(:campaigns)
      .distinct
      .includes(:students, :instructors)
  end

  scope :strictly_current, -> { where('? BETWEEN start AND end', Time.zone.now) }
  scope :current, -> { current_and_future.where('start < ?', Time.zone.now) }
  scope :ended, -> { where('end < ?', Time.zone.now) }
  # A course stays "current" for a while after the end date, during which time
  # we still check for new data and update page views. To exclude those courses
  # use "strictly_current".
  UPDATE_LENGTH = ENV['update_length'].to_i.days.seconds.to_i

  scope :current_and_future, lambda {
    where('courses.end > ?', Time.zone.now - UPDATE_LENGTH)
  }

  scope :archived, lambda {
    where('courses.end <= ?', Time.zone.now - UPDATE_LENGTH)
  }

  # A course needs a partial update if any of its timeslices still needs work:
  # a course wiki timeslice flagged needs_update or needs_reaggregation, or an
  # article-course-user-wiki timeslice flagged needs_update. This mirrors the
  # "pending work" check in MarkPurgeableCourses, so a course is never protected
  # from purging while being ineligible for the update that would clear the flag.
  scope :needs_partial_update, lambda {
    cwt_course_ids = CourseWikiTimeslice.where(needs_update: true)
                                        .or(CourseWikiTimeslice.where(needs_reaggregation: true))
                                        .select(:course_id)
    acuwt_course_ids = ArticleCourseUserWikiTimeslice.where(needs_update: true)
                                                     .distinct.select(:course_id)
    where(id: cwt_course_ids).or(where(id: acuwt_course_ids))
  }

  scope :current_or_set_to_full_update, -> { current.or(where(needs_update: true)) }

  def self.ready_for_update
    ready_for_update = current_or_set_to_full_update + needs_partial_update
    ready_for_update.uniq
  end

  VALID_SURVEY_DATE_COLUMNS = %w[start end timeline_start timeline_end].freeze

  def self.will_be_ready_for_survey(opts)
    days_offset, before, relative_to = opts.values_at(:days, :before, :relative_to)
    unless VALID_SURVEY_DATE_COLUMNS.include?(relative_to)
      raise ArgumentError, "Invalid column: #{relative_to}"
    end
    today = Time.zone.now
    ready_date = before ? today + days_offset.days : today - days_offset.days
    column = connection.quote_column_name(relative_to)
    where("courses.#{column} > ?", ready_date)
  end

  def self.ready_for_survey(opts)
    days_offset, before, relative_to = opts.values_at(:days, :before, :relative_to)
    unless VALID_SURVEY_DATE_COLUMNS.include?(relative_to)
      raise ArgumentError, "Invalid column: #{relative_to}"
    end
    today = Time.zone.now
    ready_date = before ? today + days_offset.days : today - days_offset.days
    column = connection.quote_column_name(relative_to)
    where("courses.#{column} <= ?", ready_date)
  end

  ###########
  # Aliases #
  ###########
  alias_attribute :institution, :school

  ##################
  # Course content #
  ##################
  has_many :weeks, dependent: :destroy
  has_many :blocks, through: :weeks

  has_attached_file :syllabus
  validates_attachment_content_type :syllabus,
                                    content_type: %w[application/pdf application/msword]

  validates :passcode, presence: true, if: :passcode_required?
  validates :start, presence: true
  validates :end, presence: true

  COURSE_TYPES = %w[
    ArticleScopedProgram
    BasicCourse
    ClassroomProgramCourse
    Editathon
    FellowsCohort
    LegacyCourse
    SingleUser
    VisitingScholarship
  ].freeze
  validates_inclusion_of :type, in: COURSE_TYPES

  #############
  # Callbacks #
  #############
  before_save :ensure_required_params
  before_save :reorder_weeks
  before_save :set_default_times
  before_save :check_course_times
  before_save :set_needs_update_for_timeslice
  after_create :ensure_home_wiki_in_courses_wikis
  before_destroy :retire_confidential_course_detail

  ####################
  # Instance methods #
  ####################
  delegate :students_up_to_date_with_training, to: :trained_students_manager
  delegate :students_with_overdue_training, to: :trained_students_manager

  def to_param
    # This method is used by ActiveRecord
    slug
  end

  def legacy?
    type == 'LegacyCourse'
  end

  # Overridden for some course types
  def passcode_required?
    true
  end

  # Privacy mode: `title` and `school` hold obfuscated stand-ins and the real
  # values live in the admin-only ConfidentialCourseDetail. Derived from the
  # record rather than stored as a column of its own, so the two cannot drift
  # apart. Distinct from `private`, which hides the course from non-participants.
  def confidential?
    confidential_course_detail.present?
  end

  # Privacy-mode numbers are allocated one past the highest in use, so deleting
  # the record would hand this course's number — and its on-wiki page title — to
  # the next privacy-mode course. The record stays behind with the real values
  # cleared, holding the number.
  def retire_confidential_course_detail
    confidential_course_detail&.update!(real_title: nil, real_school: nil)
  end

  def approved?
    campaigns.any? && !withdrawn
  end

  def unsubmitted?
    !submitted && campaigns.none?
  end

  # Private courses are visible only to admins and the course's participants.
  def visible_to?(user)
    return true unless private
    user.present? && user.nonvisitor?(self)
  end

  def closed?
    flags[:closed_date].present?
  end

  def tag?(query_tag)
    tags.pluck(:tag).include? query_tag
  end

  # title can be a string or a Regexp
  def find_block_by_title(title)
    title_matcher = Regexp.new(title)
    blocks.find { |block| block.title =~ title_matcher }
  end

  def training_modules
    @training_modules ||= TrainingModule.where(id: training_module_ids)
  end

  def training_module_ids
    @training_module_ids ||= Block.joins(:week).where(weeks: { course_id: id })
                                  .where.not('training_module_ids = ?', [].to_yaml)
                                  .collect(&:training_module_ids).flatten
  end

  def tracked_namespaces
    courses_wikis.includes(:wiki, :course_wiki_namespaces).map do |course_wiki|
      wiki = course_wiki.wiki
      wiki_namespaces = course_wiki.course_wiki_namespaces
      if wiki_namespaces.empty?
        { wiki:, namespace: 0 }
      else
        wiki_namespaces.map do |wiki_ns|
          { wiki:, namespace: wiki_ns.namespace }
        end
      end
    end.flatten
  end

  # Returns true if the course only tracks specific assigned/category articles.
  def only_scoped_articles_course?
    flags[:article_scoped].present?
  end

  # This is true for ArticleScopedProgram courses (by type) and
  # for any course with the explicit article_scoped flag.
  def article_scoped_enabled?
    is_a?(ArticleScopedProgram) || flags[:article_scoped].present?
  end

  # Checks if an article is in scope (assigned or in a tracked category).
  def scoped_article?(wiki, title, mw_page_id)
    return true unless only_scoped_articles_course?
    # Normally, scoped_article_titles will include all the in-scope articles
    # but if the title of an assigned article has changed, we still want to process
    # edits to that article so that we can update the Assignment#article_title.
    # A secondary check against the mw_page_ids for assigned articles covers that.
    scoped_article_titles(wiki).include?(title) ||
      assigned_article_page_ids(wiki).include?(mw_page_id)
  end

  # Returns the article timeslices for scoped articles only: ACUWT records for ACUWT
  # courses, ACT records otherwise.
  def scoped_article_timeslices
    timeslices = use_acuwt? ? article_course_user_wiki_timeslices : article_course_timeslices
    return timeslices unless only_scoped_articles_course?
    timeslices.where(article_id: scoped_article_ids)
  end

  # A Set rather than a uniq'd Array because scoped_article? looks a title up once per
  # article of every fetched timeslice; the pricier build only pays off thanks to the memo.
  def scoped_article_titles(wiki)
    @scoped_article_titles ||= {}
    @scoped_article_titles[wiki] ||= (assigned_article_titles(wiki) + category_article_titles(wiki))
                                     .to_set
  end

  def assigned_article_titles(wiki)
    @assigned_article_titles ||= {}
    @assigned_article_titles[wiki] ||= assignments.where(wiki:).pluck(:article_title).uniq
  end

  def category_article_titles(wiki)
    @category_article_titles ||= {}
    @category_article_titles[wiki] ||= categories.where(wiki:)
                                                 .inject([]) { |ids, cat| ids + cat.article_titles }
  end

  def scoped_article_ids
    assigned_article_ids + category_article_ids
  end

  def assigned_article_ids
    assignments.pluck(:article_id)
  end

  def assigned_article_page_ids(wiki)
    @assigned_article_page_ids ||= {}
    @assigned_article_page_ids[wiki] ||= Article.where(id: assigned_article_ids, wiki:)
                                                .pluck(:mw_page_id)
  end

  def category_article_ids
    categories.inject([]) { |ids, cat| ids + cat.article_ids }
  end

  # Retrieve articles based on the existing article course user wiki timeslices.
  # This includes both tracked and untracked articles, such as those that
  # don't belong to a tracked namespace.
  def articles_from_timeslices(wiki_id)
    Article.joins(:article_course_user_wiki_timeslices)
           .where(article_course_user_wiki_timeslices: { course_id: id, wiki_id: })
           .distinct
  end

  # Retrieve articles based on the existing article course timeslices.
  # This includes both tracked and untracked articles, such as those that
  # don't belong to a tracked namespace.
  # Used by cleaners that operate on article course timeslices regardless of
  # the use_acuwt flag.
  def articles_from_timeslices_legacy(wiki_id)
    Article.joins(:article_course_timeslices)
           .where(article_course_timeslices: { course_id: id })
           .where(wiki_id:)
           .distinct
  end

  def update_until
    self.end + UPDATE_LENGTH
  end

  def wiki_page?
    wiki_course_page_enabled? && home_wiki.edits_enabled?
  end

  def wiki_title
    return nil unless wiki_page?
    escaped_slug = slug.tr(' ', '_') # follow MediaWiki page name conventions: undescores for spaces
    "#{home_wiki.course_prefix}/#{escaped_slug}"
  end

  def update_wikis(updated_wikis)
    update(wikis: updated_wikis)
    ensure_home_wiki_in_courses_wikis
  end

  # The url for the on-wiki version of the course.
  def url
    # Some courses do not have corresponding on-wiki pages, so they have no wiki_title or url.
    return unless wiki_page?
    "#{home_wiki.base_url}/wiki/#{wiki_title}"
  end

  def edited_articles_courses
    articles_courses.tracked.live
  end

  def new_articles_courses
    edited_articles_courses.new_article
  end

  def new_articles_on(wiki)
    new_articles_courses.where("articles.wiki_id = #{wiki.id}")
  end

  def uploads_in_use
    uploads.where('usage_count > 0')
  end

  def word_count
    @word_count ||= WordCount.from_characters(character_sum)
  end

  def average_word_count
    return 0 if user_count.zero?
    word_count / user_count
  end

  # Flags live in one serialized column, so every save rewrites the whole hash.
  # A stale Course object that sets one flag and saves silently drops any flag
  # another process wrote in the meantime; that is how an Event Center link can
  # vanish minutes after it was confirmed (T437639). These two methods reload
  # under a row lock before writing, so a single-flag change never clobbers the
  # rest. They return the result of `save`, and raise if the receiver has
  # unsaved changes, because `with_lock` refuses to reload over them.
  def add_flag(key:, value: true)
    with_lock do
      flags[key] = value
      save
    end
  end

  def remove_flag(key)
    with_lock do
      flags.delete(key)
      save
    end
  end

  # Overridden for some course types
  def wiki_edits_enabled?
    return true unless flags.key?(:wiki_edits_enabled)
    flags[:wiki_edits_enabled]
  end

  def edit_settings
    flags['edit_settings']
  end

  def academic_system
    flags['academic_system']
  end

  def format
    flags['format']
  end

  EDIT_SETTING_KEYS = %w[
    wiki_course_page_enabled assignment_edits_enabled enrollment_edits_enabled
  ].freeze
  def edit_settings_present?
    flags.key?('edit_settings')
  end

  def wiki_course_page_enabled?
    edit_settings['wiki_course_page_enabled']
  end

  # Overridden for some course types
  def assignment_edits_enabled?
    return false unless wiki_edits_enabled?
    return true unless edit_settings_present?
    edit_settings['assignment_edits_enabled']
  end

  def enrollment_edits_enabled?
    return false unless wiki_edits_enabled?
    return true unless edit_settings_present?
    edit_settings['enrollment_edits_enabled']
  end

  FEATURE_FLAG_KEYS = %w[
    wiki_edits_enabled event_sync peer_review_count timeline_enabled
    online_volunteers_enabled stay_in_sandbox no_sandboxes
    retain_available_articles disable_student_emails review_bibliography
    declined very_long_update max_group_size article_scoped
    closed_date register_accounts
  ].freeze

  def controlled_by_event_center?
    flags[:event_sync].present?
  end

  def peer_review_count
    flags[:peer_review_count]
  end

  # An extra param added to some wiki output.
  # Overridden by FellowsCohort.
  def wiki_template_param
    nil
  end

  # Overidden by ClassroomProgramCourse
  def timeline_enabled?
    flags[:timeline_enabled].present?
  end

  def online_volunteers_enabled?
    flags[:online_volunteers_enabled].present?
  end

  def stay_in_sandbox?
    flags[:stay_in_sandbox].present?
  end

  def no_sandboxes?
    flags[:no_sandboxes].present?
  end

  def retain_available_articles?
    flags[:retain_available_articles].present?
  end

  # True once MarkPurgeableCourses has flagged this course for timeslice purging
  # (it ended long ago and has no pending timeslice work).
  def purgeable?
    flags[:purgeable].present?
  end

  # True once course's timeslice records were deleted and the course doesn't allow
  # new metadata updates.
  def finalized?
    flags[:finalized].present?
  end

  # An unfinished update log more recent than this is treated as a possibly
  # running update; an older one is stale (left behind by a deploy or restart
  # mid-update), since real updates usually take hours, not weeks.
  RUNNING_UPDATE_WINDOW = 14.days

  # True if an update might currently be running: there is an unfinished update
  # log whose start time is within RUNNING_UPDATE_WINDOW.
  def update_possibly_running?
    unfinished = flags['unfinished_update_logs']
    return false if unfinished.blank?

    cutoff = RUNNING_UPDATE_WINDOW.ago.to_f
    unfinished.values.any? { |log| log['start_time'].to_f > cutoff }
  end

  def disable_student_emails?
    flags[:disable_student_emails].present?
  end

  def review_bibliography?
    flags[:review_bibliography].present?
  end

  def declined?
    flags && flags[:declined].present?
  end

  def metadata_locked?
    flags[:purgeable].present? || flags[:finalized].present?
  end

  def clear_declined_if_submitted
    return unless submitted? && flags && flags[:declined]
    flags.delete(:declined)
  end

  def very_long_update?
    flags[:very_long_update].present?
  end

  def use_acuwt?
    flags[:use_acuwt].present?
  end

  def debug_updates?
    flags[:debug_updates].present?
  end

  def max_group_size
    flags[:max_group_size]
  end

  # TODO: find a better way to check if the course was already updated
  def was_course_ever_updated?
    flags['update_logs'].present?
  end

  # Start time of the most recent update log entry, as a DateTime (nil if the
  # course was never updated). Copied courses store this via JSON, so the flag
  # comes back as a String; we coerce it here to guarantee callers get a
  # DateTime, matching how the value is stored during a normal update.1
  def last_update_start_time
    time_from_last_update_log('start_time')
  end

  # End time of the most recent update log entry, as a DateTime (nil if the
  # course was never updated or the last update didn't finish). See
  # last_update_start_time for why coercion is needed.
  def last_update_end_time
    time_from_last_update_log('end_time')
  end

  # Overridden for ClassroomProgramCourse
  def progress_tracker_enabled?
    false
  end

  # The instructor-facing Assignments tab. Overridden for ClassroomProgramCourse
  # and FellowsCohort.
  def assignments_tab_enabled?
    false
  end

  # Whether the course may be bound to an LMS course (the Canvas integration).
  # Overridden for FellowsCohort: the integration and its security assessment
  # (docs/hecvat.md) are for the Student Program, and Scholars & Scientists
  # courses stay outside that scope.
  def lms_integration_allowed?
    true
  end

  # Overridden for some course types
  def cloneable?
    !tag?('no_clone')
  end

  def returning_instructor?
    tag?('returning_instructor')
  end

  # Mirrors the client-side inferDefaultCampaign.js term inference: derives a
  # term slug (e.g. 'fall_2026') from the course start date.
  def inferred_term
    return unless start
    year = start.year
    case start.month
    when 12 then "spring_#{year + 1}"
    when 1..4 then "spring_#{year}"
    when 5..7 then "summer_#{year}"
    when 8..11 then "fall_#{year}"
    end
  end

  # Drives the `only_if` gate on the wizard's research-study opt-in panel, which
  # stays available even while the student-facing side is held back.
  def eligible_for_active_research_experiment?
    OptInExperiment.for_course(self).present?
  end

  # Whether enrolled students should be shown anything about an active research
  # experiment. Serialized into the course JSON so the client can skip the
  # invitation lookup entirely while the student side is not live.
  def research_experiment_open_to_students?
    OptInExperiment.for_course(self)&.student_invitations_open? || false
  end

  # Overridden for some course types
  def training_library_slug
    'students'
  end

  # Whether the course can take Scholars & Scientists applications (a
  # CourseApplicationForm). Overridden for FellowsCohort.
  def applications_allowed?
    false
  end

  def account_requests_enabled?
    return true if flags[:register_accounts].present?
    campaigns.exists?(register_accounts: true)
  end

  def meetings_manager
    @meetings_manager ||= CourseMeetingsManager.new(self)
  end

  def training_progress_manager
    @training_progress_manager ||= CourseTrainingProgressManager.new(self)
  end

  def submitted_at
    tags.find_by(tag: 'submitted')&.created_at
  end

  def approved_at
    campaigns_courses.first&.created_at
  end

  def assigned_articles
    @assigned_articles ||= Article.where(id: assigned_article_ids).to_a
  end

  def assigned_articles_from_edit_data(assignment_wiki_id, mw_page_ids)
    assigned_articles.filter do |article|
      article.wiki_id == assignment_wiki_id && mw_page_ids.include?(article.mw_page_id)
    end
  end

  # Overridden for SingleUser
  def add_creator_as_editor?
    false
  end

  #################
  # Cache methods #
  #################

  def update_cache_from_timeslices
    CourseCacheManager.new(self).update_cache_from_timeslices course_wiki_timeslices
  end

  # Ensures weeks for a course have order 1..weeks.count
  # This is dangerous if creating or reordering timeline content except via
  # TimelineController, where every week is processed from the submitted params,
  # and blocks get resorted to the appropriate week if necessary.
  # Weeks are expected to have the same order as their ids.
  def reorder_weeks
    weeks.each_with_index do |week, i|
      week.update(order: i + 1)
    end
  end

  # Makes sure that the home wiki
  # is always a part of courses wikis.
  def ensure_home_wiki_in_courses_wikis
    return if wikis.include? home_wiki
    wikis.push(home_wiki)
  end

  private

  # Returns the given time field ('start_time' or 'end_time') from the most
  # recent update log entry, coerced to a DateTime. Returns nil when the course
  # has no update logs or the field is blank (e.g. an update that never
  # finished has no end_time). The value comes back as a String for courses
  # copied via JSON and as a DateTime during a normal update, so we coerce in
  # both cases to give callers a consistent type.
  def time_from_last_update_log(field)
    update_logs = flags['update_logs']
    return if update_logs.blank?

    value = update_logs.values.last[field]
    return if value.blank?

    value.to_datetime
  end

  def trained_students_manager
    TrainedStudentsManager.new(self)
  end

  def ensure_required_params
    # Halt the callback chain and do not save if require params are missing
    throw :abort unless [title, school, term, slug].count(nil).zero?

    self.timeline_start ||= start
    self.timeline_end ||= self.end
  end

  # Override start and end times if the controls are hidden from the interface.
  # use_start_and_end_times is true when the times are user-supplied.
  def set_default_times
    return if use_start_and_end_times
    self.start = start.beginning_of_day
    self.end = self.end.end_of_day
    self.timeline_start = timeline_start.beginning_of_day
    self.timeline_end = timeline_end.end_of_day
  end

  # Check if course times are invalid and if yes, set the end time to be the same
  # as that of the start time
  def check_course_times
    self.end = start if start > self.end
  end

  # If the start date changed, set needs_update to 'true' for the (maybe new)
  # first course timeslice for every wiki.
  # If the end date changed, set needs_update to 'true' for the (maybe new)
  # end course timeslice for every wiki.
  # We need to do this now because we might not be able to identify a change
  # in the start date after.
  def set_needs_update_for_timeslice
    return if new_record?
    return unless start_changed? || end_changed?
    # A date change on a legacy course would trigger a partial update, so it
    # moves to ACUWT with a full update instead.
    return move_to_acuwt_with_full_update unless use_acuwt?

    wikis.each do |wiki|
      update_timeslice_if_exists(wiki, start) if start_changed?
      update_timeslice_if_exists(wiki, self.end) if end_changed?
    end
  end

  def move_to_acuwt_with_full_update
    flags[:use_acuwt] = true
    self.needs_update = true
  end

  def update_timeslice_if_exists(wiki, date)
    timeslice = CourseWikiTimeslice.for_course_and_wiki(self, wiki).for_datetime(date).first
    return unless timeslice
    timeslice.update(needs_update: true)
  end
end
