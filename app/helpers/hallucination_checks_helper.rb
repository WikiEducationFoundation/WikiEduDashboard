# frozen_string_literal: true

# Views for GPTZero hallucination check results.
module HallucinationChecksHelper
  # The row id for a claim or citation in the result tables.
  def hallucination_row_id(kind, item)
    "hallucination-#{kind}-#{item['id']}"
  end

  # The document sent to GPTZero, with each claim and citation it found
  # colored by its verdict and linked to its row in the result tables.
  def annotated_hallucination_document(presenter)
    safe_join(presenter.document_segments.map do |text, mark|
      mark ? hallucination_mark_link(presenter, text, mark) : text
    end)
  end

  private

  def hallucination_mark_link(presenter, text, mark)
    verdict = if mark.kind == :claim
                presenter.claim_stance(mark.item)
              else
                presenter.citation_status(mark.item)
              end
    tone = verdict ? GptzeroHallucinationPresenter.tone(verdict) : 'none'
    link_to text, "##{hallucination_row_id(mark.kind, mark.item)}",
            class: "hallucination-check__mark hallucination-check__mark--#{mark.kind} " \
                   "hallucination-check--#{tone}",
            title: ["#{mark.kind.to_s.capitalize} #{mark.item['id']}", verdict].compact.join(': ')
  end
end
