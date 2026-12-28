# frozen_string_literal: true

# A staff-only record. Editing previously flagged or pre-course text on
# the same page does not trigger student or instructor mail.
class PreexistingAiTextAlert < Alert
  include PangramAlert

  # A parent match can be the student's own earlier writing that only just
  # crossed the threshold. Copies still need their own email before we route them.
  # Only an earlier emailed alert counts as page history. Even an AiEditAlert
  # can be unsent, for example when the course was private.
  def self.applicable?(evidence, emailed_page_alert)
    return false unless evidence&.dig(:preexisting) && evidence[:source] == 'same_page'

    emailed_page_alert || evidence[:before_course] == true
  end

  def main_subject
    article_title.to_s
  end
end
