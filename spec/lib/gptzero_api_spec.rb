# frozen_string_literal: true

require 'rails_helper'
require "#{Rails.root}/lib/gptzero_api"

describe GptzeroApi do
  let(:text) { 'Some prose to classify.' }
  let(:predict_url) { "#{GptzeroApi::API_URL}/v2/predict/text" }
  # Shape recorded from the live API on 2026-11-30, shortened.
  let(:result) do
    { 'version' => '2026-11-04-base', 'neatVersion' => '5.0b',
      'documents' => [{ 'predicted_class' => 'human', 'document_classification' => 'HUMAN_ONLY',
                        'completely_generated_prob' => 0.0000013, 'language' => 'en',
                        'class_probabilities' => { 'human' => 0.9999987, 'ai' => 0.0000013,
                                                   'mixed' => 0 },
                        'sentences' => [{ 'sentence' => text, 'generated_prob' => 0.00001 }],
                        'version' => '2026-11-04-base', 'inputText' => text }] }
  end

  before do
    allow(ENV).to receive(:[]).and_call_original
    allow(ENV).to receive(:[]).with('gpt_zero_api_key').and_return('gz_test')
  end

  it 'posts the text with the pinned version and returns the parsed result' do
    stub = stub_request(:post, predict_url)
           .with(body: { document: text, version: '2026-11-04-base' }.to_json,
                 headers: { 'x-api-key' => 'gz_test' })
           .to_return(status: 200, body: result.to_json)

    api = described_class.model_5_0b
    expect(api.inference(text)).to eq(result)
    expect(api.result).to eq(result)
    expect(stub).to have_been_requested
  end

  it 'raises ModelMismatch when the API answers as another English model' do
    stub_request(:post, predict_url)
      .to_return(status: 200, body: result.merge('version' => '2026-12-01-base').to_json)

    expect { described_class.model_5_0b.inference(text) }
      .to raise_error(GptzeroApi::ModelMismatch, /expected GPTZero 2026-11-04-base.*2026-12-01/)
  end

  it 'raises LanguageRerouted, not ModelMismatch, for a non-English text' do
    rerouted = result.merge('version' => '2026-11-25-multilingual')
    rerouted['documents'].first['language'] = 'es'
    stub_request(:post, predict_url).to_return(status: 200, body: rerouted.to_json)

    expect { described_class.model_5_0b.inference(text) }
      .to raise_error(GptzeroApi::LanguageRerouted, /"es" text with 2026-11-25-multilingual/)
  end

  it 'raises RequestError with the status and error on a refusal' do
    stub_request(:post, predict_url)
      .to_return(status: 400, body: { error: 'Invalid model version' }.to_json)

    expect { described_class.model_5_0b.inference(text) }
      .to raise_error(GptzeroApi::RequestError) do |e|
        expect(e.status).to eq(400)
        expect(e.message).to include('Invalid model version')
      end
  end

  it 'reads the credits left from the usage endpoint' do
    stub_request(:get, "#{GptzeroApi::API_URL}/v3/usage-stats")
      .with(headers: { 'x-api-key' => 'gz_test' })
      .to_return(status: 200, body: { data: { credits_left: 19_998_653, credits_used: 1_347,
                                              plan: 'API' } }.to_json)

    expect(described_class.credit_balance).to eq(19_998_653)
  end

  describe '.hallucination_check' do
    let(:check_url) { "#{GptzeroApi::API_URL}/v2/hallucination-check/text" }
    # Shape recorded from the live API on 2026-12-01, shortened.
    let(:check_result) do
      { 'version' => 2, 'inputText' => text,
        'bibliographic_citations' => [{ 'id' => 0, 'text' => '[1] Author. Title.',
                                        'citation_exists' => { 'status' => 'fake' } }],
        'claims' => [], 'sources' => [] }
    end

    it 'posts the document and returns the parsed result' do
      stub = stub_request(:post, check_url)
             .with(body: { document: text }.to_json, headers: { 'x-api-key' => 'gz_test' })
             .to_return(status: 200, body: check_result.to_json)

      expect(described_class.hallucination_check(text)).to eq(check_result)
      expect(stub).to have_been_requested
    end

    it 'raises RequestError for an error that arrives after the response started' do
      late_error = { error: 'Not enough credits', status: 429, code: 'out_of_credits' }
      stub_request(:post, check_url).to_return(status: 200, body: late_error.to_json)

      expect { described_class.hallucination_check(text) }
        .to raise_error(GptzeroApi::RequestError) do |e|
          expect(e.status).to eq(429)
          expect(e.message).to include('out_of_credits')
        end
    end

    it 'raises RequestError on a refusal' do
      stub_request(:post, check_url)
        .to_return(status: 400, body: { error: 'Text too long' }.to_json)

      expect { described_class.hallucination_check(text) }
        .to raise_error(GptzeroApi::RequestError, /HTTP 400.*Text too long/)
    end
  end
end
