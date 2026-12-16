# frozen_string_literal: true

# A staff-only record. Editing previously flagged or pre-course text on
# the same page does not trigger student or instructor mail.
class PreexistingAiTextAlert < Alert
  include PangramAlert

  # A parent match can be the student's own earlier writing that only just
  # crossed the threshold. Copies still need their own email before we route them.
  # Only an earlier AiEditAlert counts as page history: it sent mail about AI text
  # on this page. A silent match sent none, so it can't stand in for one, or a
  # student's own text could be silenced on a page nobody was ever told about.
  def self.applicable?(evidence, emailed_page_alert)
    return false unless evidence&.dig(:preexisting) && evidence[:source] == 'same_page'

    emailed_page_alert || evidence[:before_course] == true
  end

  def main_subject
    article_title.to_s
  end
end
