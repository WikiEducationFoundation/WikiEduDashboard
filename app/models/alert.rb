# frozen_string_literal: true

# == Schema Information
#
# Table name: alerts
#
#  id             :integer          not null, primary key
#  course_id      :integer
#  user_id        :integer
#  article_id     :integer
#  revision_id    :integer
#  type           :string(255)
#  email_sent_at  :datetime
#  created_at     :datetime         not null
#  updated_at     :datetime         not null
#  message        :text(65535)
#  target_user_id :integer
#  subject_id     :integer
#  resolved       :boolean          default(FALSE)
#  details        :text(65535)
#

class Alert < ApplicationRecord
  belongs_to :article
  belongs_to :course
  belongs_to :user
  belongs_to :target_user, class_name: 'User'

  include ArticleHelper
  include ArticleViewerLinker

  serialize :details, type: Hash

  ALERT_TYPES = %w[
    ActiveCourseAlert
    AiEditAlert
    AiSpikeAlert
    ArticlesForDeletionAlert
    BadWorkAlert
    BlockedEditsAlert
    BlockedUserAlert
    ContinuedCourseActivityAlert
    CheckTimelineAlert
    DeletedUploadsAlert
    DeUserfyingAlert
    DiscretionarySanctionsAssignmentAlert
    DiscretionarySanctionsEditAlert
    DYKNominationAlert
    EarlyEnrollmentAlert
    FirstEnrolledStudentAlert
    GANominationAlert
    HighQualityArticleAssignmentAlert
    HighQualityArticleEditAlert
    MainspaceAiFollowupAlert
    NeedHelpAlert
    NoTaEnrolledAlert
    NoEnrolledStudentsAlert
    NoMedTrainingForCourseAlert
    OnboardingAlert
    OverdueTrainingAlert
    OverEnrollmentAlert
    PossiblePlagiarismAlert
    PreexistingAiTextAlert
    ProductiveCourseAlert
    ProtectedArticleAssignmentAlert
    ReviewRequestAlert
    SandboxedCourseMainspaceAlert
    SurveyResponseAlert
    UnsubmittedCourseAlert
    UntrainedStudentsAlert
    InstructorNotificationAlert
  ].freeze
  validates_inclusion_of :type, in: ALERT_TYPES

  RESOLVABLE_ALERT_TYPES = %w[
    AiSpikeAlert
    ArticlesForDeletionAlert
    BadWorkAlert
    CheckTimelineAlert
    ContinuedCourseActivityAlert
    DiscretionarySanctionsAssignmentAlert
    DiscretionarySanctionsEditAlert
    DYKNominationAlert
    GANominationAlert
    HighQualityArticleAssignmentAlert
    HighQualityArticleEditAlert
    OverEnrollmentAlert
  ].freeze

  PUBLIC_ALERT_TYPES = %w[
    ActiveCourseAlert
    ArticlesForDeletionAlert
    BlockedEditsAlert
    BlockedUserAlert
    ContinuedCourseActivityAlert
    DeletedUploadsAlert
    DiscretionarySanctionsAssignmentAlert
    DiscretionarySanctionsEditAlert
    DYKNominationAlert
    GANominationAlert
    HighQualityArticleAssignmentAlert
    HighQualityArticleEditAlert
    NoEnrolledStudentsAlert
    PossiblePlagiarismAlert
    ProductiveCourseAlert
    ProtectedArticleAssignmentAlert
    UnsubmittedCourseAlert
    UntrainedStudentsAlert
    SandboxedCourseMainspaceAlert
  ].freeze

  scope :pangram_alerts, -> { where(type: %w[AiEditAlert PreexistingAiTextAlert]) }
  scope :nonprivate, -> { where(type: PUBLIC_ALERT_TYPES) }

  def course_url
    "https://#{ENV['dashboard_url']}/courses/#{course.slug}"
  end

  def user_profile_url
    "https://#{ENV['dashboard_url']}/users/#{user.username}"
  end

  def alert_list_url
    "https://#{ENV['dashboard_url']}/alerts_list/#{id}"
  end

  def user_contributions_url
    courses_user&.contribution_url
  end

  # Returns the web diff url for the revision, e.g.,
  # https://en.wikipedia.org/w/index.php?title=Eva_Hesse&diff=prev&oldid=655980945
  # Note: this assumes revision_id field contains a mediawiki revision id
  def revision_url
    return if article.nil? || revision_id.nil?
    title = article.escaped_full_title
    "#{article.wiki.base_url}/w/index.php?title=#{title}&diff=prev&oldid=#{revision_id}"
  end

  def content_experts
    course.nonstudents.where(greeter: true)
  end

  def email_content_expert
    return if emails_disabled?
    return if course.nil?
    experts = content_experts
    return if experts.empty?
    experts.each { |expert| AlertMailer.send_alert_email(self, expert) }
    update(email_sent_at: Time.zone.now)
  end

  def email_course_admins
    return if emails_disabled?
    admins = course.nonstudents.where(permissions: 1)
    admins.each do |admin|
      AlertMailer.send_alert_email(self, admin)
    end
    update(email_sent_at: Time.zone.now)
  end

  def email_target_user
    return if emails_disabled?
    return if target_user.nil?
    AlertMailer.send_alert_email(self, target_user)
    update(email_sent_at: Time.zone.now)
  end

  def email_classroom_program_manager
    return if emails_disabled?
    recipient = SpecialUsers.classroom_program_manager
    # return unless recipient
    AlertMailer.send_alert_email(self, recipient)
    update(email_sent_at: Time.zone.now)
  end

  # Disable emails for specific alert types in application.yml, like so:
  #   ProductiveCourseAlert_email_disabled: 'true'
  def emails_disabled?
    ENV["#{self.class}_emails_disabled"] == 'true'
  end

  # This can be used to copy dashboard emails to Salesforce
  def bcc_to_salesforce_email
    ENV['bcc_to_salesforce_email']
  end

  # Used when rendering individual views for alerts.
  def details_to_show
    details
  end

  def to_partial_path
    'alerts_list/alert'
  end

  #########################
  # Type-specific methods #
  #########################

  def main_subject
    raise NotImplementedError
  end

  def url
    raise NotImplementedError
  end

  def ticket_body
    raise NotImplementedError
  end

  def reply_to
    SpecialUsers.technical_help_staff&.email
  end

  def resolvable?
    false
  end

  def opt_out_link
    nil
  end

  def resolve_explanation
    <<~EXPLANATION
      Resolving the alert should be done if the situation that caused it is no
      longer going on. The Dashboard will create a new alert if it detects the
      same situation again.
    EXPLANATION
  end

  def courses_user
    return unless course && user
    @courses_user ||= CoursesUsers.find_by(course_id: course.id, user_id: user.id)
  end
end
