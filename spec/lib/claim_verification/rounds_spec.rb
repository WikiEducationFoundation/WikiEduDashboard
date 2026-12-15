# frozen_string_literal: true

require 'rails_helper'
require_dependency "#{Rails.root}/lib/claim_verification/rounds"

describe ClaimVerification::Rounds do
  let(:rounds) { described_class.new }

  # The real declaration: a missing feedback line would otherwise surface as a
  # blank feedback panel in front of a student.
  describe 'config/claim_verification_rounds.yml' do
    before { real_verification_rounds }

    it 'declares every round completely' do
      expect(rounds.errors).to be_empty
    end

    it 'has three rounds of three claims' do
      expect(rounds.rounds.map { |round| round.claim_ids.length }).to eq([3, 3, 3])
    end
  end

  # The mechanics, against a stand-in declaration so that changing the claims
  # doesn't invalidate them.
  describe 'with a stand-in declaration' do
    let(:declaration) do
      { 'undetermined_feedback' => 'Try another.',
        'rounds' => [
          { 'key' => 'supported', 'correct_verdict' => 'full_support',
            'claims' => [{ 'id' => 11, 'feedback' => feedback('A') },
                         { 'id' => 12, 'feedback' => feedback('B') }] },
          { 'key' => 'unsupported', 'correct_verdict' => 'unsupported',
            'claims' => [{ 'id' => 21, 'feedback' => feedback('C') }] }
        ] }
    end

    def feedback(prefix)
      %w[full_support partial_support unsupported contradicted]
        .index_with { |verdict| "#{prefix}: #{verdict}" }
    end

    before { allow(described_class).to receive(:definition).and_return(declaration) }

    it 'numbers the rounds in the order declared' do
      expect(rounds.rounds.map { |round| [round.number, round.key] })
        .to eq([[1, 'supported'], [2, 'unsupported']])
    end

    it 'finds the round a claim is offered in' do
      expect(rounds.round_for(21).key).to eq('unsupported')
    end

    it 'finds no round for a claim outside the exercise' do
      expect(rounds.round_for(99)).to be_nil
    end

    it 'marks the round\'s verdict correct and others not' do
      expect(rounds.correct?(12, 'full_support')).to be true
      expect(rounds.correct?(12, 'partial_support')).to be false
      expect(rounds.correct?(21, 'unsupported')).to be true
    end

    it 'never marks "undetermined" correct' do
      expect(rounds.correct?(11, 'undetermined')).to be false
    end

    it 'has no correct answer for a claim outside the exercise' do
      expect(rounds.correct?(99, 'full_support')).to be false
    end

    it 'gives the claim\'s own feedback for a verdict' do
      expect(rounds.feedback(12, 'contradicted')).to eq('B: contradicted')
    end

    it 'gives the shared line for "undetermined"' do
      expect(rounds.feedback(21, 'undetermined')).to eq('Try another.')
    end

    it 'gives no feedback for a claim outside the exercise' do
      expect(rounds.feedback(99, 'undetermined')).to be_nil
    end

    it 'accepts a complete declaration' do
      expect(rounds.errors).to be_empty
    end

    it 'reports a claim missing feedback for a verdict' do
      declaration['rounds'][0]['claims'][1]['feedback'].delete('partial_support')
      expect(rounds.errors).to eq(['claim 12 has no feedback for partial_support'])
    end

    it 'reports a correct verdict the form does not offer' do
      declaration['rounds'][1]['correct_verdict'] = 'mostly_supports'
      expect(rounds.errors).to include('round unsupported: mostly_supports is not a verdict')
    end

    it 'reports a claim offered in two rounds' do
      declaration['rounds'][1]['claims'] << { 'id' => 11, 'feedback' => feedback('D') }
      expect(rounds.errors).to include('claim 11 is in more than one round')
    end

    it 'reports missing "undetermined" feedback' do
      declaration.delete('undetermined_feedback')
      expect(rounds.errors).to include('undetermined_feedback is missing')
    end
  end
end
