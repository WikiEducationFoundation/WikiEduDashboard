# frozen_string_literal: true

require 'rails_helper'

describe GptzeroHallucinationPresenter do
  let(:result) do
    { 'bibliographic_citations' => [
        { 'id' => 1, 'citation_exists' => { 'status' => 'exist' } },
        { 'id' => 2, 'citation_exists' => { 'status' => 'fake' } },
        { 'id' => 3, 'citation_exists' => nil }
      ],
      'claims' => [{ 'id' => 1, 'agree_with_citation' => { 'stance' => 'support' } },
                   { 'id' => 2, 'agree_with_citation' => nil }],
      'sources' => [{ 'id' => 1, 'citation_id' => 2, 'claim_id' => nil },
                    { 'id' => 2, 'citation_id' => nil, 'claim_id' => 1 },
                    { 'id' => 3, 'citation_id' => nil, 'claim_id' => 1 }] }
  end
  let(:presenter) { described_class.new(result) }

  it 'tallies citation statuses and claim stances, skipping unchecked ones' do
    expect(presenter.citation_status_counts).to eq('exist' => 1, 'fake' => 1)
    expect(presenter.claim_stance_counts).to eq('support' => 1)
  end

  it 'finds the sources for each citation and claim' do
    expect(presenter.sources_for_citation(result['bibliographic_citations'][1]).pluck('id'))
      .to eq([1])
    expect(presenter.sources_for_claim(result['claims'][0]).pluck('id')).to eq([2, 3])
    expect(presenter.sources_for_claim(result['claims'][1])).to eq([])
  end

  it 'handles a missing result' do
    expect(described_class.new(nil).citations).to eq([])
  end
end
