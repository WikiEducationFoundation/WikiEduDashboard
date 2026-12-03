# frozen_string_literal: true

require_dependency "#{Rails.root}/app/services/get_revision_plaintext"

# The text the Dashboard would extract from an edit that was never saved: the wikitext a
# revision would have after the edit, diffed against that revision and extracted exactly as
# GetRevisionPlaintext extracts a real edit. Used for the AI half of the detector
# comparison's short-text sample, whose AI edits are applied to the revision a student
# edited but not saved to Wikipedia.
class GetProposedEditPlaintext < GetRevisionPlaintext
  def initialize(from_rev, wikitext, wiki)
    @proposed_wikitext = wikitext
    super(nil, wiki, diff_mode: true, from_rev:)
  end

  private

  def fetch_diff_table
    result = @article_content.proposed_edit_diff(@from_rev, @proposed_wikitext)
    return if result.nil?

    @article_title = result[:title]
    @mw_page_id = result[:page_id]
    @diff_table = result[:diff_html]
  end
end
