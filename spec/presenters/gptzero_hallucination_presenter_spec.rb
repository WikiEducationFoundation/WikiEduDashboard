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

  it 'lists tallies with good verdicts first and bad ones last' do
    statuses = %w[fake unverifiable exist]
    citations = statuses.map { |status| { 'citation_exists' => { 'status' => status } } }
    counted = described_class.new({ 'bibliographic_citations' => citations })
    expect(counted.citation_status_counts.keys).to eq(%w[exist unverifiable fake])
  end

  describe '#document_segments' do
    let(:document) { "A claim. Another claim.\n\nReferences\n[1] A source." }
    let(:claim) { { 'id' => 0, 'text' => 'A claim.', 'indices' => { 'start' => 0, 'end' => 8 } } }
    let(:citation) do
      { 'id' => 0, 'text' => '[1] A source.', 'indices' => { 'start' => 37, 'end' => 50 } }
    end
    let(:segments) do
      described_class.new({ 'claims' => claims, 'bibliographic_citations' => [citation] },
                          document:).document_segments
    end
    let(:claims) { [claim] }

    it 'splits the document into marked claims and citations and the text between' do
      expect(segments.map(&:first).join).to eq(document)
      expect(segments.map { |text, mark| [text, mark&.kind] })
        .to eq([['A claim.', :claim], [" Another claim.\n\nReferences\n", nil],
                ['[1] A source.', :citation]])
    end

    it 'finds the text when the indices do not point at it' do
      claims << { 'id' => 1, 'text' => 'Another claim.',
                  'indices' => { 'start' => 3, 'end' => 17 } }
      expect(segments.select(&:last).map(&:first)).to include('Another claim.')
    end

    it 'leaves out claims that are not in the document or overlap an earlier one' do
      claims << { 'id' => 1, 'text' => 'Not there.' }
      claims << { 'id' => 2, 'text' => 'claim.', 'indices' => { 'start' => 2, 'end' => 8 } }
      expect(segments.select(&:last).map { |_, mark| mark.item['id'] }).to eq([0, 0])
      expect(segments.map(&:first).join).to eq(document)
    end
  end

  it 'handles a missing result' do
    expect(described_class.new(nil).citations).to eq([])
  end
end
