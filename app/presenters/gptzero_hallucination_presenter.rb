# frozen_string_literal: true

# Reads a stored GPTZero hallucination check result for the result page. The
# result lists citations (reference-list entries), claims (sentences, cited or
# not) and the sources GPTZero found, each source pointing at the citation or
# claim it was found for. See lib/gptzero_api.rb for the endpoint.
class GptzeroHallucinationPresenter
  # A claim or citation located in the document: kind is :claim or :citation.
  Mark = Struct.new(:kind, :item, :range, keyword_init: true)

  # How each verdict is colored. Values GPTZero gives that aren't listed here
  # are shown as neither good nor bad.
  TONES = { 'exist' => 'good', 'support' => 'good',
            'fake' => 'bad', 'contradict' => 'bad' }.freeze
  TONE_ORDER = %w[good other bad].freeze

  def self.tone(verdict)
    TONES.fetch(verdict.to_s, 'other')
  end

  # document is the text sent to GPTZero, which the claim and citation
  # indices point into.
  def initialize(result, document: nil)
    @result = result || {}
    @document = document.to_s
  end

  def citations
    Array(@result['bibliographic_citations'])
  end

  def claims
    Array(@result['claims'])
  end

  # GPTZero's id for the scan, when the API key saves scans to its history.
  # It is not the id in the scan's web-app URL (app.gptzero.me/documents/...),
  # and the result doesn't include that one, so the scan can't be linked.
  def scan_id
    @result['id'].presence
  end

  def citation_status(citation)
    citation.dig('citation_exists', 'status')
  end

  def claim_stance(claim)
    claim.dig('agree_with_citation', 'stance')
  end

  # { 'exist' => 30, 'fake' => 2, ... }, good first and bad last.
  def citation_status_counts
    tally(citations.map { |citation| citation_status(citation) })
  end

  # { 'support' => 12, 'contradict' => 1, ... }, for cited claims.
  def claim_stance_counts
    tally(claims.map { |claim| claim_stance(claim) })
  end

  def sources_for_citation(citation)
    sources_by(:citation_id)[citation['id']] || []
  end

  def sources_for_claim(claim)
    sources_by(:claim_id)[claim['id']] || []
  end

  # The document as [text, mark] pairs in order, where mark is the claim or
  # citation that text belongs to, or nil for the text between them.
  def document_segments
    segments = []
    position = 0
    marks.each do |mark|
      segments << [@document[position...mark.range.begin], nil] if mark.range.begin > position
      segments << [@document[mark.range], mark]
      position = mark.range.end
    end
    segments << [@document[position..], nil] if position < @document.length
    segments
  end

  private

  def tally(verdicts)
    verdicts.compact.tally.sort_by { |verdict, _| TONE_ORDER.index(self.class.tone(verdict)) }.to_h
  end

  def sources_by(field)
    @sources_by ||= {}
    @sources_by[field] ||= Array(@result['sources']).group_by { |source| source[field.to_s] }
  end

  # Claims and citations that can be found in the document, in order, with
  # any that overlap an earlier one left out.
  def marks
    located = claims.map { |claim| locate(:claim, claim) } +
              citations.map { |citation| locate(:citation, citation) }
    position = 0
    located.compact.sort_by { |mark| mark.range.begin }.select do |mark|
      next false if mark.range.begin < position
      position = mark.range.end
      true
    end
  end

  # Uses GPTZero's indices when they point at the item's text. Otherwise, in
  # case GPTZero counts characters differently, falls back to the first place
  # the text appears.
  def locate(kind, item)
    text = item['text'].to_s
    return if text.empty?
    start = item.dig('indices', 'start')
    found = start.is_a?(Integer) && @document[start, text.length] == text
    start = @document.index(text) unless found
    return if start.nil?
    Mark.new(kind:, item:, range: start...(start + text.length))
  end
end
