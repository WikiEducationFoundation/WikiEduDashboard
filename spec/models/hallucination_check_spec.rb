# frozen_string_literal: true

require 'rails_helper'

describe HallucinationCheck do
  it 'estimates credits at 4 per word plus 400 per reference' do
    check = described_class.new(document: 'text', word_count: 1000, reference_count: 10)
    expect(check.estimated_credits).to eq(8000)
  end

  it 'has no estimate when references were not counted' do
    check = described_class.new(document: 'text', word_count: 1000)
    expect(check.estimated_credits).to be_nil
  end
end
