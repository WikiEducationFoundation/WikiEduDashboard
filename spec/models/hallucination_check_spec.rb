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

  describe '#lost?' do
    let(:check) { described_class.new(document: 'text', status: described_class::RUNNING) }

    it 'is false while the GPTZero call could still be running' do
      check.started_at = (described_class::LOST_AFTER - 1.minute).ago
      expect(check).not_to be_lost
      expect(check).not_to be_finished
      expect(check.display_status).to eq(described_class::RUNNING)
    end

    it 'is true for a check still running after the call must have ended' do
      check.started_at = (described_class::LOST_AFTER + 1.minute).ago
      expect(check).to be_lost
      expect(check).to be_finished
      expect(check.display_status).to eq(described_class::LOST)
    end

    it 'is false for a finished check, however long ago it started' do
      check.assign_attributes(status: described_class::COMPLETE, started_at: 1.day.ago)
      expect(check).not_to be_lost
    end
  end
end
