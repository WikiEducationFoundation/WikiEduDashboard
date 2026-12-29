# frozen_string_literal: true
# == Schema Information
#
# Table name: users
#
#  id                  :integer          not null, primary key
#  username            :string(255)
#  created_at          :datetime
#  updated_at          :datetime
#  trained             :boolean          default(FALSE)
#  global_id           :integer
#  remember_created_at :datetime
#  remember_token      :string(255)
#  wiki_token          :string(255)
#  wiki_secret         :string(255)
#  permissions         :integer          default(0)
#  real_name           :string(255)
#  email               :string(255)
#  onboarded           :boolean          default(FALSE)
#  greeted             :boolean          default(FALSE)
#  greeter             :boolean          default(FALSE)
#  locale              :string(255)
#  chat_password       :string(255)
#  chat_id             :string(255)
#  registered_at       :datetime
#  first_login         :datetime
#

require_dependency "#{Rails.root}/lib/utils"

#= User model
class User < ApplicationRecord
  alias_attribute :wiki_id, :username
  before_validation :ensure_valid_email
  after_save :update_assignment_sandbox_urls, if: :saved_change_to_username?
  include MediawikiUrlHelper

  #############
  # Constants #
  #############
  module Permissions
    NONE  = 0
    ADMIN = 1
    INSTRUCTOR = 2
    SUPER_ADMIN = 3
  end
  validates :permissions, inclusion: {
    in: [Permissions::NONE, Permissions::ADMIN, Permissions::INSTRUCTOR, Permissions::SUPER_ADMIN]
  }

  # Include default devise modules. Others available are:
  # :confirmable, :lockable, :timeoutable and :omniauthable
  devise :rememberable, :omniauthable, omniauth_providers: %i[mediawiki mediawiki_signup]

  has_many :courses_users, class_name: 'CoursesUsers', dependent: :destroy
  has_many :campaigns_users, class_name: 'CampaignsUsers', dependent: :destroy
  has_many :survey_notifications, through: :courses_users
  has_many :courses, -> { distinct }, through: :courses_users

  has_many :instructor_roles, -> { where(role: CoursesUsers::Roles::INSTRUCTOR_ROLE) },
           class_name: 'CoursesUsers'
  has_many :instructed_courses, through: :instructor_roles, source: :course
  has_many :staff_roles, -> { where(role: CoursesUsers::Roles::WIKI_ED_STAFF_ROLE) },
           class_name: 'CoursesUsers'
  has_many :supported_courses, -> { distinct }, through: :staff_roles, source: :course

  has_many :campaigns, -> { distinct }, through: :campaigns_users
  has_many :course_user_wiki_timeslices
  has_many :assignments
  has_many :uploads, class_name: 'CommonsUpload'
  has_many :training_modules_users, class_name: 'TrainingModulesUsers'
  has_one :user_profile, dependent: :destroy
  has_many :lti_contexts, dependent: :destroy
  has_many :retention_stats, dependent: :destroy

  has_many :assignment_suggestions

  scope :admin, -> { where(permissions: [Permissions::ADMIN, Permissions::SUPER_ADMIN]) }
  scope :instructor, -> { where(permissions: Permissions::INSTRUCTOR) }
  scope :trained, -> { where(trained: true) }
  scope :ungreeted, -> { where(greeted: false) }

  scope :current, -> { joins(:courses).merge(Course.current).distinct }
  scope :strictly_current, -> { joins(:courses).merge(Course.strictly_current) }
  scope :from_courses, lambda { |courses|
    joins(:courses_users).where(courses_users: { course: courses })
  }
  scope :role, lambda { |role|
    roles = { 'student' => CoursesUsers::Roles::STUDENT_ROLE,
              'instructor' => CoursesUsers::Roles::INSTRUCTOR_ROLE,
              'online_volunteer' => CoursesUsers::Roles::ONLINE_VOLUNTEER_ROLE,
              'campus_volunteer' => CoursesUsers::Roles::CAMPUS_VOLUNTEER_ROLE,
              'wiki_ed_staff' => CoursesUsers::Roles::WIKI_ED_STAFF_ROLE }
    joins(:courses_users).where(courses_users: { role: roles[role] })
  }

  ####################
  # Class method(s)  #
  ####################
  def self.search_by_email(email)
    User.where('lower(email) like ?', "#{email}%")
  end

  def self.search_by_real_name(real_name)
    User.where('lower(real_name) like ?', "%#{real_name}%")
  end

  ####################
  # Instance methods #
  ####################
  def recent_course
    courses_users.order(id: :desc).first&.course
  end
  def roles(course)
    { id:, admin: admin?, campaign_organizer: campaign_organizer?(course) }
  end

  def talk_page
    "User talk:#{username}"
  end

  def user_page
    "User:#{username}"
  end

  def url_encoded_username
    url_encoded_mediawiki_title username
  end

  def userpage_url(course)
    "#{course.home_wiki.base_url}/wiki/User:#{url_encoded_username}"
  end

  def admin?
    [Permissions::ADMIN, Permissions::SUPER_ADMIN].include? permissions
  end

  def super_admin?
    permissions == Permissions::SUPER_ADMIN
  end

  def instructor_permissions?
    permissions == Permissions::INSTRUCTOR
  end

  def course_instructor?
    @course_instructor ||= courses_users.exists?(role: CoursesUsers::Roles::INSTRUCTOR_ROLE)
  end

  def active_course_instructor?
    courses_users
      .joins(:course)
      .where(role: CoursesUsers::Roles::INSTRUCTOR_ROLE)
      .merge(Course.strictly_current)
      .exists?
  end

  def instructor?(course)
    courses_users.exists?(role: CoursesUsers::Roles::INSTRUCTOR_ROLE, course_id: course.id)
  end

  # A user is a returning instructor if they have at least one approved course
  # where they are an instructor.
  def returning_instructor?
    courses.any? { |course| instructor?(course) && course.approved? }
  end

  def student?(course)
    courses_users.exists?(role: CoursesUsers::Roles::STUDENT_ROLE, course_id: course.id)
  end

  def course_student?
    @course_student ||= courses_users.exists?(role: CoursesUsers::Roles::STUDENT_ROLE)
  end

  def nonvisitor?(course)
    return true if admin?
    !course_roles(course).empty?
  end

  # returns an array of roles a user has in a given course
  def course_roles(course)
    return [] unless course
    course.courses_users.where(user_id: id).order('role DESC').pluck(:role)
  end

  def highest_role(course)
    return CoursesUsers::Roles::INSTRUCTOR_ROLE if admin?

    roles = course_roles(course)

    return CoursesUsers::Roles::VISITOR_ROLE if roles.empty?

    roles.first
  end

  EDITING_ROLES = [CoursesUsers::Roles::INSTRUCTOR_ROLE,
                   CoursesUsers::Roles::WIKI_ED_STAFF_ROLE].freeze
  def can_edit?(course)
    return true if admin?
    return false if course.nil?
    return true if course_roles(course).any? { |role| EDITING_ROLES.include?(role) }
    return true if campaign_organizer?(course)
    false
  end

  def campaign_organizer?(course)
    CampaignsUsers.exists?(user: self, campaign: course.campaigns,
                           role: CampaignsUsers::Roles::ORGANIZER_ROLE)
  end

  REAL_NAME_ROLES = [CoursesUsers::Roles::INSTRUCTOR_ROLE,
                     CoursesUsers::Roles::WIKI_ED_STAFF_ROLE].freeze
  def can_see_real_names?(course)
    return true if admin?
    course_roles(course).any? { |role| REAL_NAME_ROLES.include?(role) }
  end

  def email_preferences_token
    (user_profile || create_user_profile).email_preferences_token
  end

  def mapped_articles(course)
    article_maps = course.articles_courses.map do |ac|
      {
        article_id: ac.article.id,
        article_title: ac.article.title
      }
    end

    article_maps.uniq { |article| article[:article_id] }
  end

  def taught_courses_with_edited_articles(viewer: nil)
    courses = visible_taught_courses(viewer)

    courses.map do |course|
      {
        course_title: course.title,
        course_slug: course.slug,
        articles: mapped_articles(course),
        users: course.users.distinct.map { |u| { username: u.username } }
      }
    end
  end

  def visible_taught_courses(viewer)
    scope = instructed_courses
    unless viewer&.admin? || viewer == self
      scope = scope.merge(Course.where(private: true).or(Course.submitted_or_in_campaign))
    end
    scope.includes(articles_courses: :article, courses_users: :user)
         .select { |course| course.visible_to?(viewer) }
  end

  SECRET_ATTRIBUTES = %w[wiki_token wiki_secret remember_token chat_password].freeze

  # Exclude tokens/secrets from json output. Overriding serializable_hash
  # rather than to_json also covers as_json, users inside a rendered hash,
  # and jbuilder views that pass users through.
  def serializable_hash(options = nil)
    super.except(*SECRET_ATTRIBUTES)
  end

  def profile_image
    return unless user_profile
    user_profile.image&.present? ? user_profile.image.url(:thumb) : user_profile.image_file_link
  end

  private

  def ensure_valid_email
    self.email = nil if ValidatesEmailFormatOf::validate_email_format(email)
  end

  # After a user's name is changed on the wiki, we may need to update their
  # assignment sandbox URLs so that they don't point to the old, now-defunct userspace.
  # https://api.rubyonrails.org/classes/ActiveRecord/AttributeMethods/Dirty.html#method-i-saved_change_to_attribute
  def update_assignment_sandbox_urls
    UpdateAssignmentSandboxUrls.new(self).update
  end
end
