# frozen_string_literal: true

require 'rails_helper'

describe VerificationClaimResponse do
  let(:wiki) { Wiki.get_or_create(language: 'en', project: 'wikipedia') }
  let(:course) { create(:course) }
  let(:user) { create(:user) }
  let(:claim) do
    VerificationClaim.create!(wiki:, sentence: 'Sea otters use rocks as tools.')
  end

  # Every question the exercise currently requires, answered.
  let(:complete_answers) do
    { 'source_access' => 'accessed', 'verdict' => 'full_support' }
  end

  let(:base_attributes) do
    { user:, course:, verification_claim: claim, answers: complete_answers }
  end

  it 'is valid when every required question is answered' do
    expect(described_class.new(base_attributes)).to be_valid
  end

  it 'reads one answer by question id' do
    response = described_class.new(base_attributes)
    expect(response.answer('verdict')).to eq('full_support')
  end

  it 'has no answer for a question the exercise did not ask' do
    response = described_class.new(base_attributes)
    expect(response.answer('claim_location')).to be_nil
  end

  it 'rejects an answer outside the set its question offers' do
    answers = complete_answers.merge('source_access' => 'maybe')
    expect(described_class.new(base_attributes.merge(answers:))).not_to be_valid
  end

  it 'rejects a required question left unanswered' do
    answers = complete_answers.except('verdict')
    expect(described_class.new(base_attributes.merge(answers:))).not_to be_valid
  end

  it 'rejects a response with no answers at all' do
    expect(described_class.new(base_attributes.merge(answers: {}))).not_to be_valid
  end

  # The verify-the-claim step is gated on having got the source, so its verdict
  # isn't required of a student who couldn't.
  it 'allows a no-source response without the verify-step answers' do
    answers = complete_answers.except('verdict')
                              .merge('source_access' => 'nonexistent',
                                     'source_access_notes' => 'No trace of it.')
    expect(described_class.new(base_attributes.merge(answers:))).to be_valid
  end

  it 'allows only one response per claim per student' do
    described_class.create!(base_attributes)
    duplicate = described_class.new(base_attributes)
    expect(duplicate).not_to be_valid
  end

  it 'allows the same student to respond to multiple claims in a course' do
    described_class.create!(base_attributes)
    other_claim = VerificationClaim.create!(wiki:, sentence: 'Another claim.')
    second = described_class.new(base_attributes.merge(verification_claim: other_claim))
    expect(second).to be_valid
  end

  describe 'attempts' do
    it 'starts with none' do
      expect(described_class.new(base_attributes).attempts).to eq([])
    end

    it 'keeps every checked verdict in order, with when' do
      response = described_class.new(base_attributes)
      response.record_attempt('unsupported', at: Time.zone.parse('2027-01-20 10:00'))
      response.record_attempt('full_support', at: Time.zone.parse('2027-01-20 10:05'))
      response.save!
      expect(response.reload.attempts.pluck('verdict')).to eq(%w[unsupported full_support])
      expect(Time.zone.parse(response.attempts.last['at']))
        .to eq(Time.zone.parse('2027-01-20 10:05'))
    end
  end

  describe 'rounds' do
    let(:declaration) do
      { 'undetermined_feedback' => 'Try another.',
        'rounds' => [{ 'key' => 'partial', 'correct_verdict' => 'partial_support',
                       'claims' => [{ 'id' => claim.id, 'feedback' => {} }] }] }
    end

    before do
      allow(ClaimVerification::Rounds).to receive(:definition).and_return(declaration)
    end

    it 'is correct when the latest verdict is its round\'s' do
      answers = complete_answers.merge('verdict' => 'partial_support')
      expect(described_class.new(base_attributes.merge(answers:))).to be_correct
    end

    it 'is not correct on any other verdict' do
      expect(described_class.new(base_attributes)).not_to be_correct
    end

    it 'stores the round it was recorded in' do
      response = described_class.create!(base_attributes.merge(round: 'partial'))
      expect(response.reload.round).to eq('partial')
      expect(response).not_to be_legacy
    end

    it 'treats a response with no round as one from before the rounds' do
      expect(described_class.new(base_attributes)).to be_legacy
    end

    it 'is done once completed_at is set' do
      response = described_class.new(base_attributes)
      expect(response).not_to be_done
      response.completed_at = Time.zone.now
      expect(response).to be_done
    end
  end
end
