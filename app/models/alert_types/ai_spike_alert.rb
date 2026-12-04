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

# Alert for a course that has a recent spike in AiEditAlerts
class AiSpikeAlert < Alert
  def main_subject
    course.slug
  end

  def url
    course_url
  end

  def resolvable?
    !resolved
  end

  def send_email
    email_classroom_program_manager
  end

  # The recent AiEditAlerts on pages likely to end up in mainspace that triggered this alert
  def priority_alerts
    AiEditAlert.where(id: details[:recent_priority_alert_ids])
               .includes(:user, :article).order(:created_at)
  end
end
