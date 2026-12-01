# frozen_string_literal: true

require_dependency "#{Rails.root}/lib/utils/wiki_url_parser"
require_dependency "#{Rails.root}/lib/wiki_api/article_content"
require_dependency "#{Rails.root}/lib/ai/hallucination_check_document"

# Creates a HallucinationCheck from pasted text or a wiki URL and queues it.
#
# Pasted text is sent as given. A URL is resolved as the AI detectors on the
# admin AI tools page resolve it (see WikiUrlParser#revision_target): a diff
# checks the text the diff added, a permanent link the whole revision, and a
# page URL its latest revision. The document is built here, in the request,
# so that only the GPTZero call runs in the background.
#
# On failure, `check` is nil and `error` says why.
class CreateHallucinationCheck
  attr_reader :check, :error

  NO_TEXT_ERROR = 'No checkable text found'
  OVER_LIMIT_ERROR = 'Too large to check: estimated cost is over ' \
                     "#{HallucinationCheck::MAX_ESTIMATED_CREDITS.to_fs(:delimited)} credits"

  def initialize(requester:, url: nil, plain_text: nil)
    @requester = requester
    @url = url.to_s.strip
    @plain_text = plain_text.to_s.strip
    perform
  end

  private

  def perform
    attributes = @plain_text.present? ? pasted_text_attributes : wiki_attributes
    return if attributes.nil?
    return over_limit if over_limit?(attributes)

    @check = HallucinationCheck.create!(requester: @requester, **attributes)
    HallucinationCheckWorker.perform_async(@check.id)
  end

  # GPTZero doesn't say how it finds references in plain text, so they aren't
  # counted.
  def pasted_text_attributes
    { document: @plain_text, word_count: @plain_text.split.size }
  end

  def wiki_attributes
    parser = WikiUrlParser.new(@url)
    target = revision_target(parser)
    return unsupported_url if target.nil?

    document = HallucinationCheckDocument.new(revision_html(parser.wiki, target))
    return no_text if document.text.blank?

    { wiki: parser.wiki, mw_rev_id: target[:rev_id], url: @url.first(1000),
      document: document.text, word_count: document.text.split.size,
      reference_count: document.reference_count }
  end

  def revision_target(parser)
    return if parser.wiki.nil?
    target = parser.revision_target
    return target if target
    # A diff=next URL selects a revision we can't resolve from the URL alone.
    return if parser.revision_selector? || parser.title.nil?

    rev_id = WikiApi::ArticleContent.new(parser.wiki).latest_revision_id(parser.title)
    { rev_id:, from_rev: nil, diff_mode: false } if rev_id
  end

  def revision_html(wiki, target)
    GetRevisionHtmlWithCitations.new(target[:rev_id], wiki, diff_mode: target[:diff_mode],
                                                             from_rev: target[:from_rev]).html
  end

  # The same message the AI detector form gives.
  def unsupported_url
    @error = "Unsupported URL: #{@url}"
    nil
  end

  def no_text
    @error = NO_TEXT_ERROR
    nil
  end

  # Pasted text's references aren't counted, so its words alone are held to the
  # limit.
  def over_limit?(attributes)
    credits = HallucinationCheck.credits_for(word_count: attributes[:word_count],
                                             reference_count: attributes[:reference_count])
    credits > HallucinationCheck::MAX_ESTIMATED_CREDITS
  end

  def over_limit
    @error = OVER_LIMIT_ERROR
    nil
  end
end
