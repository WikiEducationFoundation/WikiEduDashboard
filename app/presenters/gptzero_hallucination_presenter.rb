# frozen_string_literal: true

# Reads a stored GPTZero hallucination check result for the result page. The
# result lists citations (reference-list entries), claims (sentences, cited or
# not) and the sources GPTZero found, each source pointing at the citation or
# claim it was found for. See lib/gptzero_api.rb for the endpoint.
class GptzeroHallucinationPresenter
  def initialize(result)
    @result = result || {}
  end

  def citations
    Array(@result['bibliographic_citations'])
  end

  def claims
    Array(@result['claims'])
  end

  # GPTZero's id for the scan, when the API key saves scans to its history.
  def scan_id
    @result['id'].presence
  end

  # { 'exist' => 30, 'fake' => 2, ... }
  def citation_status_counts
    citations.map { |citation| citation.dig('citation_exists', 'status') }.compact.tally
  end

  # { 'support' => 12, 'contradict' => 1, ... }, for cited claims.
  def claim_stance_counts
    claims.map { |claim| claim.dig('agree_with_citation', 'stance') }.compact.tally
  end

  def sources_for_citation(citation)
    sources_by(:citation_id)[citation['id']] || []
  end

  def sources_for_claim(claim)
    sources_by(:claim_id)[claim['id']] || []
  end

  private

  def sources_by(field)
    @sources_by ||= {}
    @sources_by[field] ||= Array(@result['sources']).group_by { |source| source[field.to_s] }
  end
end
