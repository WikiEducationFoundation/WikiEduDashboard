# frozen_string_literal: true

require 'rails_helper'

describe RunHallucinationCheck do
  let(:check) { HallucinationCheck.create!(document: 'Claim.[1] [1] Source.', word_count: 3) }
  let(:result) { { 'version' => 1, 'inputText' => check.document, 'claims' => [] } }

  it 'stores the result without the echoed document' do
    allow(GptzeroApi).to receive(:hallucination_check).with(check.document).and_return(result)
    described_class.new(check)

    check.reload
    expect(check.status).to eq(HallucinationCheck::COMPLETE)
    expect(check.result).to eq('version' => 1, 'claims' => [])
    expect(check.started_at).to be_present
    expect(check.completed_at).to be_present
  end

  it 'fails the check when GPTZero refuses it' do
    allow(GptzeroApi).to receive(:hallucination_check)
      .and_raise(GptzeroApi::RequestError.new(429, '{"code":"out_of_credits"}'))
    described_class.new(check)

    check.reload
    expect(check.status).to eq(HallucinationCheck::FAILED)
    expect(check.error).to include('out_of_credits')
  end

  it 'fails the check when the request times out' do
    allow(GptzeroApi).to receive(:hallucination_check).and_raise(Faraday::TimeoutError)
    described_class.new(check)

    expect(check.reload.status).to eq(HallucinationCheck::FAILED)
  end

  it 'does not call GPTZero again for a check that has already started' do
    check.update!(status: HallucinationCheck::RUNNING)
    allow(GptzeroApi).to receive(:hallucination_check)
    described_class.new(check)

    expect(GptzeroApi).not_to have_received(:hallucination_check)
  end
end
