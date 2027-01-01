# frozen_string_literal: true

require_dependency "#{Rails.root}/lib/ai/preexisting_text_matcher"
require_dependency "#{Rails.root}/lib/ai/prose_sentences"
require_dependency "#{Rails.root}/lib/wiki_api"

# Decides whether the AI-flagged text of an edit was already there before the
# student's edit, so the alert is about pre-existing text rather than the student's
# own writing. The text is compared, in order, with:
# 1. the same page just before the edit (an edit to existing text sends the whole
#    changed paragraph to Pangram, so old AI text there can trigger an alert);
# 2. the live article assigned for the page's sandbox, as of the edit (a student
#    copying an article into a sandbox to work on it);
# 3. any other article an exact-phrase search turns up for a flagged window that
#    is still unexplained.
# It stops at the first step that accounts for every flagged window.
#
# result: { preexisting:, source:, references:, windows: }
# - source: 'same_page' when the page before the edit accounts for every flagged
#   window; 'other_article' when another article was needed; nil when not pre-existing.
# - references: the texts compared, as { kind:, title:, rev_id: }.
# - windows: for each flagged window, in the order given, its coverage overall and by
#   reference and the character ranges of it that were found; coverage is nil for a
#   window too short to measure.
# - before_course and course_start_revisions: optional extra evidence for
#   same-page matches when the caller supplies the course start.
class ClassifyPreexistingAiText
  # The share of a flagged window's words that must already be there.
  COVERAGE_THRESHOLD = 0.8
  # At most this many exact-phrase searches per edit. A copy almost always comes
  # from one article, which then accounts for every window it supplied.
  MAX_SEARCHES = 1
  PROBE_WORDS = 8

  attr_reader :result

  # page_id: the MediaWiki page id of the edited page. Another page's revision that turns
  # out to belong to this page (a sandbox later moved to the article title takes its
  # history with it) is the edit itself, not a source, so it's skipped.
  def initialize(wiki:, flagged_texts:, page_title:, page_id:, parent_rev_id:, rev_time:,
                 user_id: nil, course_id: nil, course_start: nil)
    @wiki = wiki
    @page_id = page_id
    @flagged_texts = flagged_texts.map(&:to_s)
    # A window too short for the matcher to measure says nothing either way, so the
    # decision rests on the rest; the report still lists every window, in order.
    @measurable_texts = @flagged_texts.select { |text| PreexistingTextMatcher.measurable?(text) }
    @page_title = page_title.to_s.tr('_', ' ')
    @parent_rev_id = parent_rev_id.to_i
    @rev_time = rev_time
    @user_id = user_id
    @course_id = course_id
    @references = {}
    @wiki_api = WikiApi.new(wiki)
    classify
    check_course_start(course_start) if @result[:source] == 'same_page' && course_start
  end

  private

  def classify
    return finish if @measurable_texts.empty?

    add_reference('same_page', @page_title, @parent_rev_id) if @parent_rev_id.positive?
    return finish('same_page') if all_covered?

    add_article_reference('assigned_article', assigned_article_title)
    search_other_articles unless all_covered?
    finish(all_covered? ? 'other_article' : nil)
  end

  def finish(source = nil)
    @result = { preexisting: !source.nil?, source:,
                references: @references.values.pluck(:meta), windows: window_report }
  end

  # A sandbox may already contain a copy of the assigned article. Compare
  # against both histories at course start, never against the edit itself.
  def check_course_start(start)
    return unless start < @rev_time

    baseline = {}
    rev_id = revision_id_at(start, pageids: @page_id) if @page_id.present?
    baseline[@page_title] = rev_id if rev_id
    title = assigned_article_title
    if title.present? && title != @page_title
      baseline[title] = revision_id_at(start, titles: title, redirects: true)
    end
    baseline.compact!
    texts = baseline.transform_values { |id| revision_text(id) }
    matcher = PreexistingTextMatcher.new(texts)
    @result[:course_start_revisions] = baseline
    @result[:before_course] = @measurable_texts.all? do |text|
      matcher.coverage(text) >= COVERAGE_THRESHOLD
    end
  end

  def all_covered?
    uncovered_texts.empty?
  end

  def uncovered_texts
    @measurable_texts.reject { |text| matcher.coverage(text) >= COVERAGE_THRESHOLD }
  end

  def window_report
    @flagged_texts.map do |text|
      next { coverage: nil, by_reference: {}, covered_ranges: [] } unless
        PreexistingTextMatcher.measurable?(text)

      { coverage: matcher.coverage(text).round(3),
        by_reference: matcher.coverage_by_reference(text).transform_values { |v| v.round(3) },
        covered_ranges: matcher.covered_ranges(text).map { |range| [range.begin, range.end] } }
    end
  end

  def matcher
    @matcher ||= PreexistingTextMatcher.new(@references.transform_values { |ref| ref[:text] })
  end

  def add_reference(kind, title, rev_id)
    return if rev_id.nil?

    key = "#{title} (#{rev_id})"
    return if @references.key?(key)

    @references[key] = { text: revision_text(rev_id), meta: { kind:, title:, rev_id: } }
    @matcher = nil
  end

  def revision_text(rev_id)
    existing = @references.values.find { |ref| ref[:meta][:rev_id] == rev_id }
    return existing[:text] if existing

    GetRevisionPlaintext.new(rev_id, @wiki, diff_mode: false).plain_text.to_s
  end

  def add_article_reference(kind, title)
    return if title.blank? || title == @page_title
    return if @references.values.any? { |ref| ref[:meta][:title] == title }

    add_reference(kind, title, revision_id_at(@rev_time, titles: title, redirects: true))
  end

  # The assigned article whose sandbox this page is, or a subpage of (an outline).
  def assigned_article_title
    return unless @page_title.start_with?('User:', 'Draft:') && @user_id && @course_id

    assignments = Assignment.where(user_id: @user_id, course_id: @course_id, wiki: @wiki)
                            .includes(:wiki)
    matches = assignments.filter_map do |assignment|
      next if assignment.sandbox_url.blank?

      sandbox = assignment.sandbox_pagename.tr('_', ' ')
      next unless @page_title == sandbox || @page_title.start_with?("#{sandbox}/")

      [sandbox, assignment.article_title]
    end
    # A nested sandbox and its subpages belong to the most specific assignment.
    matches.max_by { |sandbox, _| sandbox.length }&.last&.tr('_', ' ')
  end

  def search_other_articles
    uncovered_texts.first(MAX_SEARCHES).each do |text|
      phrase = probe_phrase(text)
      next unless phrase

      title = exact_phrase_titles(phrase).find { |t| t != @page_title }
      add_article_reference('other_article', title)
    end
  end

  # A run of words from the middle of the window's longest sentence, for an
  # exact-phrase search. Rendered text drops footnote markers and templates, so a run
  # inside one sentence is the likeliest to match the article's searchable text.
  def probe_phrase(text)
    sentence = ProseSentences.new(text).sentences.max_by(&:length)
    words = sentence.to_s.scan(/[[:alpha:]][[:alpha:]'’-]*/)
    return if words.size < PROBE_WORDS

    start = [(words.size - PROBE_WORDS) / 2, 0].max
    words[start, PROBE_WORDS].join(' ')
  end

  # Follow redirects only for an external title. A sandbox later moved to
  # that title carries its history there and cannot be its own source.
  def revision_id_at(time, **target)
    response = @wiki_api.query(**target, prop: 'revisions', rvlimit: 1,
                               rvdir: 'older', rvstart: time.utc.iso8601, rvprop: 'ids')
    page = response&.data&.dig('pages')&.values&.first
    return if page.nil? || (target[:titles] && page['pageid'].to_i == @page_id.to_i)

    page.dig('revisions')&.first&.dig('revid')
  end

  # Titles of up to three articles whose current text contains phrase.
  def exact_phrase_titles(phrase)
    response = @wiki_api.query(list: 'search', srsearch: %("#{phrase}"), srnamespace: 0,
                               srlimit: 3, srprop: '')
    response&.data&.dig('search').to_a.pluck('title')
  end
end
