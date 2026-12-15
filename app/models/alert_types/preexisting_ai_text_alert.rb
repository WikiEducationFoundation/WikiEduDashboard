# frozen_string_literal: true

# A staff-only record. Editing previously flagged or pre-course text on
# the same page does not trigger student or instructor mail.
class PreexistingAiTextAlert < Alert
  include PangramAlert

  # A parent match can be the student's own earlier writing that only just
  # crossed the threshold. Copies still need their own email before we route them.
  def self.applicable?(evidence, prior_page_alert_id)
    return false unless evidence&.dig(:preexisting) && evidence[:source] == 'same_page'

    prior_page_alert_id.present? || evidence[:before_course] == true
  end

  def main_subject
    article_title.to_s
  end
end
