# frozen_string_literal: true

# == Schema Information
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

# Alert for suspected AI-generated text on edited pages
class AiEditAlert < Alert
  ####################
  # Alert generation #
  ####################

  def self.generate_alert_from_pangram(revision_id:, user_id:, course_id:,
                                       article_id:, article_title:, pangram_details:)
    details = pangram_details
    details[:article_title] = article_title
    add_same_page_alert(course_id, article_id, details)
    add_same_user_alert(course_id, user_id, details)
    add_prior_alert_count_for_course(course_id, details)
    add_prior_alert_counts_by_type(course_id, details)
    alert = create!(revision_id:,
                    user_id:,
                    course_id:,
                    article_id:,
                    details:)

    alert.send_alert_emails
  end

  # Is there another alert for the same
  # course and article? If so, this could
  # might have triggered from a different
  # edit but with the same AI-detected text.
  def self.add_same_page_alert(course_id, article_id, details)
    prior_alert = AiEditAlert.find_by(course_id:, article_id:)
    return unless prior_alert

    details[:prior_alert_for_page] = prior_alert.id
  end

  # Is there another alert for the same
  # course and user, long enough ago that they
  # should have gotten an earlier message
  # telling them to avoid AI?
  def self.add_same_user_alert(course_id, user_id, details)
    prior_alerts = AiEditAlert.where(course_id:, user_id:).where('created_at < ?', 1.day.ago)
    return unless prior_alerts.any?

    details[:prior_alert_for_user] = prior_alerts.last.id
  end

  # Tracks the total number of emailed AiEditAlerts for this course.
  # Used by omnibus_advice_sent? to detect legacy alerts from before
  # the per-type advice email system was introduced.
  def self.add_prior_alert_count_for_course(course_id, details)
    # We're only counting alerts that had sent emails.
    prior_alert_count = AiEditAlert.where(course_id:).where.not(email_sent_at: nil).count
    details[:prior_alert_count_for_course] = prior_alert_count
  end

  # Tracks the number of prior emailed alerts for this course by page type category,
  # parallel to prior_alert_count_for_course. The mailer uses these counts to decide
  # whether to send type-specific instructor advice emails.
  def self.add_prior_alert_counts_by_type(course_id, details)
    prior_alerts = AiEditAlert.where(course_id:).where.not(email_sent_at: nil)
    details[:prior_omnibus_advice_sent] = omnibus_advice_sent?(prior_alerts)
    prior_page_types = prior_alerts.map(&:page_type)
    details[:prior_exercise_alerts] = prior_page_types.count { |t| EXERCISE_PAGE_TYPES.include?(t) }
    details[:prior_sandbox_alerts] = prior_page_types.count { |t| t == :sandbox }
    details[:prior_mainspace_alerts] = prior_page_types.count { |t| t == :mainspace }
  end

  # True if any prior alert triggered the legacy omnibus advice email.
  # Old alerts have prior_alert_count_for_course: 0 but lack the per-type
  # count keys introduced in the new system — that absence is the signal.
  def self.omnibus_advice_sent?(prior_alerts)
    prior_alerts.any? do |a|
      a.details[:prior_alert_count_for_course]&.zero? &&
        !a.details.key?(:prior_exercise_alerts)
    end
  end
  private_class_method :omnibus_advice_sent?

  ####################
  # Instance methods #
  ####################

  def main_subject
    mainspace_signal = article&.mainspace? ? ' (live article)' : ''
    repeat_page = prior_alert_id_for_page.present? ? ' (again)' : ''
    repeat_user = prior_alert_id_for_user.present? ? ' (same user)' : ''
    beginning = (mainspace? || non_exercise_sandbox?) ? 'Action needed: fact verification' : 'Suspected AI edit' # rubocop:disable Layout/LineLength

    "#{beginning}#{mainspace_signal}#{repeat_user}. Page: #{article&.title}#{repeat_page} — #{course&.title}" # rubocop:disable Layout/LineLength
  end

  def email_template_name
    if course.type == 'ClassroomProgramCourse'
      'student_program_email'
    else
      'email'
    end
  end

  def wiki
    article&.wiki || Wiki.default_wiki
  end

  def url
    "#{wiki.base_url}/w/index.php?diff=#{revision_id}"
  end

  def page_url
    article&.url || url
  end

  def pangram_url
    details[:pangram_share_link]
  end

  def pangram_headline
    details[:headline_result]
  end

  def pangram_prediction
    details[:pangram_prediction]
  end

  def average_ai_likelihood
    details[:average_ai_likelihood]
  end

  def fraction_ai_generated
    details[:fraction_ai_content]
  end

  def fraction_ai_assisted
    details[:fraction_mixed_content]
  end

  def max_ai_likelihood
    details[:max_ai_likelihood]
  end

  def predicted_ai_window_count
    details[:predicted_ai_window_count]
  end

  def predicted_llm
    details[:predicted_llm]
  end

  def followup_template
    'ai_edit_alert'
  end

  def followup_link
    "https://#{ENV['dashboard_url']}/alert_followup/#{id}"
  end

  # Returns the responses from the student, or nil if they never responded
  def followup_student
    details["followup_#{user.username}"]
  end

  def followups
    details.select { |k, _| k.to_s.include?('followup') }
  end

  # Returns the responses from non-students, or an empty hash if none responded.
  # The hash keys are the username who responded the questionnaire.
  def followup_non_student
    followups.reject { |k, _| k.to_s.include?(user.username) }
             .transform_keys { |k| k.delete_prefix('followup_') }
  end

  def followup?
    !followups.empty?
  end

  # Returns the latest followup timestamp, or falls back to updated_at if no
  # followup includes a :timestamp field.
  def followup_timestamp
    return nil unless followup?
    followups.map { |_k, v| v[:timestamp] }.max || updated_at
  end

  def details_to_show
    details.reject { |k, _| k.to_s.include?('followup') }
  end

  def article_title
    details[:article_title]
  end

  EXERCISE_PAGE_TYPES = %i[choose_an_article evaluate_an_article outline].freeze

  def advice_email_type
    return :exercise if EXERCISE_PAGE_TYPES.include?(page_type)
    return :sandbox if page_type == :sandbox
    return :mainspace if page_type == :mainspace
  end

  NO_EMAIL_TYPES = [
    :bibliography, # Lists of references are where we see false positives
    :peer_review # This is intended for a fellow student so no need to flag it
  ].freeze
  def send_alert_emails
    return if NO_EMAIL_TYPES.include? page_type
    return if course&.private # Don't send emails for private courses.

    AiEditAlertMailer.send_emails(self)
    update(email_sent_at: Time.zone.now)
  end

  def prior_alert_id_for_page
    details[:prior_alert_for_page]
  end

  def prior_alert_id_for_user
    details[:prior_alert_for_user]
  end

  def mainspace?
    page_type == :mainspace
  end

  def non_exercise_sandbox?
    page_type == :sandbox
  end

  def page_type # rubocop:disable Metrics/MethodLength,Metrics/CyclomaticComplexity
    case article_title
    when /Choose an Article/
      :choose_an_article
    when /Evaluate an Article/
      :evaluate_an_article
    when %r{/Bibliography}
      :bibliography
    when %r{/Outline}
      :outline
    when /Peer Review/
      :peer_review
    when /^User:/ # catchall for other sandboxes
      :sandbox
    when /^Draft:/
      :draft
    when /^Talk:/
      :talk_page
    when /^User talk:/
      :user_talk
    when /^Template talk:/
      :template_talk
    else
      namespaced_title? ? :unknown : :mainspace
    end
  end

  # Namespace names and aliases on English Wikipedia, the only wiki that gets
  # AI alerts. A title that contains a colon is in mainspace unless the text
  # before the first colon is one of these, e.g. "Star Wars: A New Hope".
  EN_WIKI_NAMESPACES = [
    'Talk', 'User', 'User talk', 'Wikipedia', 'Wikipedia talk', 'WP', 'WT',
    'Project', 'Project talk', 'File', 'File talk', 'Image', 'Image talk',
    'MediaWiki', 'MediaWiki talk', 'Template', 'Template talk', 'Help', 'Help talk',
    'Category', 'Category talk', 'Portal', 'Portal talk', 'Draft', 'Draft talk',
    'TimedText', 'TimedText talk', 'Module', 'Module talk', 'Event', 'Event talk',
    'Special', 'Media'
  ].to_set.freeze

  def namespaced_title?
    return false unless article_title&.include?(':')

    EN_WIKI_NAMESPACES.include?(article_title.split(':', 2).first.tr('_', ' ').strip)
  end

  # This will only work for mainspace, and might exclude
  # revisions that happened after the alert but during the same timeslice.
  def characters_added_after_alert
    @chars_added_after ||= timeslices_after_alert.sum(:character_sum)
  end

  # Like characters_added_after_alert, but only counts the alerted user's additions.
  def characters_added_by_user_after_alert
    @chars_added_by_user_after ||= timeslices_after_alert.where(user_id:).sum(:character_sum)
  end

  def timeslices_after_alert
    ArticleCourseUserWikiTimeslice.where(course_id:, article_id:).where('start > ?', created_at)
  end

  def to_partial_path
    'alerts_list/ai_edit_alert'
  end
end
