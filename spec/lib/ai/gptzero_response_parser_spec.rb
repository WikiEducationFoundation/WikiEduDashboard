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

  it 'strips the submitted text and sentence texts without changing the response' do
    cleaned = parser.clean_result

    expect(cleaned['documents'].first).not_to have_key('inputText')
    expect(cleaned['documents'].first['sentences']).to all(satisfy { |s| !s.key?('sentence') })
    expect(cleaned['documents'].first['sentences'].first['generated_prob']).to eq(0.05)
    expect(response['documents'].first['inputText']).to eq('First. Second. Third.')
  end
end
