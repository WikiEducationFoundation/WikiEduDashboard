# frozen_string_literal: true

require 'rails_helper'
require "#{Rails.root}/lib/ai/gptzero_response_parser"

describe GptzeroResponseParser do
  let(:key) { RevisionAiScore::GPTZERO_5_0B_KEY }
  let(:response) do
    { 'version' => '2026-11-04-base', 'neatVersion' => '5.0b',
      'documents' => [{ 'predicted_class' => 'mixed', 'completely_generated_prob' => 0.42,
                        'class_probabilities' => { 'human' => 0.1, 'ai' => 0.3, 'mixed' => 0.6 },
                        'inputText' => 'First. Second. Third.',
                        'sentences' => [
                          { 'sentence' => 'First.', 'generated_prob' => 0.05,
                            'class_probabilities' => { 'paraphrased' => 0.01 } },
                          { 'sentence' => 'Second.', 'generated_prob' => 0.97,
                            'class_probabilities' => { 'paraphrased' => 0.8 } },
                          { 'sentence' => 'Third.', 'generated_prob' => 0.6,
                            'class_probabilities' => { 'paraphrased' => 0.2 } }
                        ] }] }
  end

  subject(:parser) { described_class.new(key, response) }

  it 'reads the verdict, whole-text probability and sentence scores' do
    expect(parser.label).to eq('Mixed')
    expect(parser.document_score).to eq(0.42)
    expect(parser.average_ai_likelihood).to eq(0.42)
    expect(parser.max_ai_likelihood).to eq(0.97)
    expect(parser.mean_window_score).to be_within(0.0001).of(0.54)
  end

  it 'fills the shared summary, with paraphrased sentences as the humanizer signal' do
    expect(parser.summary).to include(
      'check_type' => 'GPTZero 5.0b', 'vendor' => 'gptzero',
      'model_version' => '2026-11-04-base', 'label' => 'Mixed', 'document_score' => 0.42,
      'max_score' => 0.97, 'window_count' => 3, 'windows_above_0_5' => 2,
      'windows_above_0_9' => 1, 'humanized_window_count' => 1, 'max_humanizer_score' => 0.8,
      'fraction_ai' => nil
    )
  end

  it 'normalizes the verdicts and passes unknown ones through' do
    { 'human' => 'Human', 'ai' => 'AI', 'unsure' => 'unsure' }.each do |raw, label|
      response['documents'].first['predicted_class'] = raw
      expect(described_class.new(key, response).label).to eq(label)
    end
  end

  it 'stores compact sentence scores without the texts or constant fields' do
    response['documents'].first['confidence_thresholds_raw'] = { 'identity' => {} }
    cleaned = parser.clean_result
    doc = cleaned['documents'].first

    expect(doc.keys)
      .not_to include('inputText', 'sentences', 'paragraphs', 'confidence_thresholds_raw')
    expect(doc['sentence_scores']).to eq(
      'generated_prob' => [0.05, 0.97, 0.6], 'paraphrased' => [0.01, 0.8, 0.2],
      'highlight_sentence_for_ai' => [nil, nil, nil]
    )
    expect(response['documents'].first['inputText']).to eq('First. Second. Third.')
  end

  it 'reads a stored response as it reads the live one' do
    stored = described_class.new(key, parser.clean_result)

    expect(stored.summary).to eq(parser.summary)
    expect(described_class.new(key, stored.clean_result).clean_result).to eq(stored.clean_result)
  end

  it 'rounds sentence scores to six significant digits' do
    response['documents'].first['sentences'].first['generated_prob'] = 0.00032602598557381356

    expect(parser.clean_result['documents'].first['sentence_scores']['generated_prob'].first)
      .to eq(0.000326026)
  end

  it 'stores the longest comparison texts in well under the 64 KB details column' do
    # The longest core texts are about 8,400 words and 55,000 characters: some
    # 600 sentences in 200 paragraphs, counting headings and list items.
    rng = Random.new(1)
    doc = response['documents'].first
    doc['sentences'] = Array.new(600) do
      { 'sentence' => 'x' * 90, 'generated_prob' => rng.rand * 1e-3,
        'class_probabilities' => { 'human' => 0.99, 'ai' => 0.000123,
                                   'paraphrased' => rng.rand * 1e-4 },
        'highlight_sentence_for_ai' => false, 'perplexity' => 0, 'should_mask' => false }
    end
    doc['paragraphs'] = Array.new(200) do |i|
      { 'start_sentence_index' => i * 3, 'num_sentences' => 3,
        'completely_generated_prob' => rng.rand * 1e-3 }
    end

    expect(parser.clean_result.to_yaml.bytesize).to be < 40_000
  end
end
