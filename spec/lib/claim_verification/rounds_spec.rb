# frozen_string_literal: true

require 'rails_helper'
require_dependency "#{Rails.root}/lib/claim_verification/rounds"

describe ClaimVerification::Rounds do
  let(:rounds) { described_class.new }
  let(:wiki) { Wiki.get_or_create(language: 'en', project: 'wikipedia') }

  # The real declaration: a missing feedback line would otherwise surface as a
  # blank feedback panel in front of a student.
  describe 'config/claim_verification_rounds.yml' do
    before { real_verification_rounds }

    it 'declares every round completely' do
      expect(rounds.errors).to be_empty
    end

    it 'has three rounds of three claims' do
      expect(rounds.rounds.map { |round| round.claims.length }).to eq([3, 3, 3])
    end

    it 'writes out every claim a student is shown, with no database ids' do
      rounds.rounds.flat_map(&:claims).each do |claim|
        expect(claim.fields.keys).not_to include('id')
        expect(claim.fields.values_at('article_title', 'mw_rev_id', 'ref_id', 'sentence',
                                      'cite_text', 'source_url')).to all(be_present)
      end
    end

    it 'creates its claims in a database that lacks them' do
      claims = rounds.verification_claims.values
      expect(claims.length).to eq(9)
      expect(claims).to all(be_persisted)
      expect(claims.map(&:wiki)).to all(eq(wiki))
    end

    # The harvester numbers footnotes in the diff, so production's records of
    # these claims mostly carry a different ref_id from the file's (eg
    # Psychology of art: cite_note-:8-1 harvested, cite_note-:8-24 declared).
    it 'uses a harvested record whose footnote id differs from the file' do
      declared = rounds.rounds.first.claims.first
      harvested = VerificationClaim.create!(declared.attributes.merge(wiki:,
                                                                      ref_id: 'cite_note-:8-1'))
      expect { described_class.new.verification_claims }
        .to change(VerificationClaim, :count).by(8)
      expect(described_class.new.verification_claims[declared]).to eq(harvested)
      expect(described_class.new.round_for(harvested).number).to eq(1)
    end
  end

  # The mechanics, against a stand-in declaration so that changing the claims
  # doesn't invalidate them.
  describe 'with a stand-in declaration' do
    def claim_fields(prefix, mw_rev_id)
      { 'article_title' => "Article_#{prefix}", 'mw_rev_id' => mw_rev_id,
        'ref_id' => 'cite_note-1', 'sentence' => "Claim #{prefix}.",
        'cite_text' => "Source #{prefix}", 'source_url' => "https://example.org/#{prefix}" }
    end

    def feedback(prefix)
      %w[full_support partial_support unsupported contradicted]
        .index_with { |verdict| "#{prefix}: #{verdict}" }
    end

    def declared(prefix, mw_rev_id)
      claim_fields(prefix, mw_rev_id).merge('feedback' => feedback(prefix))
    end

    let(:declaration) do
      { 'wiki' => { 'language' => 'en', 'project' => 'wikipedia' },
        'undetermined_feedback' => 'Try another.',
        'rounds' => [
          { 'key' => 'supported', 'correct_verdict' => 'full_support',
            'claims' => [declared('A', 101), declared('B', 101)] },
          { 'key' => 'unsupported', 'correct_verdict' => 'unsupported',
            'claims' => [declared('C', 102)] }
        ] }
    end

    # The database's records of the declared claims, as harvested.
    let(:claim_b) { VerificationClaim.create!(claim_fields('B', 101).merge('wiki' => wiki)) }
    let(:claim_c) { VerificationClaim.create!(claim_fields('C', 102).merge('wiki' => wiki)) }
    let(:outside_claim) { VerificationClaim.create!(claim_fields('Z', 999).merge('wiki' => wiki)) }

    before { allow(described_class).to receive(:definition).and_return(declaration) }

    it 'numbers the rounds in the order declared' do
      expect(rounds.rounds.map { |round| [round.number, round.key] })
        .to eq([[1, 'supported'], [2, 'unsupported']])
    end

    describe '#verification_claims' do
      it 'stores the original sentence when creating a claim with a display correction' do
        declaration['rounds'].first['claims'].first['display_sentence'] = 'Corrected claim A.'
        claim = rounds.verification_claims.values.first
        expect(rounds.claim_for_display(claim).sentence).to eq('Corrected claim A.')
        expect(claim.reload.sentence).to eq('Claim A.')
        expect(rounds.feedback(claim, 'full_support')).to eq('A: full_support')
        expect(described_class.new.verification_claims.values.first).to eq(claim)
      end

      it 'uses the record with the claim\'s revision and sentence' do
        claim_b
        expect(rounds.verification_claims.values[1]).to eq(claim_b)
      end

      it 'creates a claim the database lacks, from its declared fields' do
        claim = rounds.verification_claims.values[0]
        expect(claim).to be_persisted
        expect(claim.attributes).to include(claim_fields('A', 101).merge('wiki_id' => wiki.id))
      end

      it 'creates nothing on a second look' do
        described_class.new.verification_claims
        expect { rounds.verification_claims }.not_to change(VerificationClaim, :count)
      end

      it 'does not take the same sentence from another revision' do
        other = VerificationClaim.create!(claim_fields('B', 555).merge('wiki' => wiki))
        expect(rounds.verification_claims.values[1]).not_to eq(other)
      end

      it 'uses a record of the sentence with another footnote id when it is the only one' do
        other = VerificationClaim.create!(claim_fields('B', 101).merge(wiki:,
                                                                      ref_id: 'cite_note-2'))
        expect(rounds.verification_claims.values[1]).to eq(other)
        expect(rounds.correct?(other, 'full_support')).to be(true)
      end

      it 'prefers the record with the declared footnote id over an older one' do
        VerificationClaim.create!(claim_fields('B', 101).merge(wiki:, ref_id: 'cite_note-2'))
        expected = claim_b
        expect(rounds.verification_claims.values[1]).to eq(expected)
      end
    end

    it 'finds the round a claim is offered in' do
      expect(rounds.round_for(claim_c).key).to eq('unsupported')
    end

    it 'finds no round for a claim outside the exercise' do
      expect(rounds.round_for(outside_claim)).to be_nil
    end

    it 'finds no round for the same sentence and revision on another wiki' do
      declaration['wiki'] = { 'language' => 'es', 'project' => 'wikipedia' }
      expect(rounds.round_for(claim_c)).to be_nil
    end

    it 'marks the round\'s verdict correct and others not' do
      expect(rounds.correct?(claim_b, 'full_support')).to be true
      expect(rounds.correct?(claim_b, 'partial_support')).to be false
      expect(rounds.correct?(claim_c, 'unsupported')).to be true
    end

    it 'never marks "undetermined" correct' do
      expect(rounds.correct?(claim_b, 'undetermined')).to be false
    end

    it 'has no correct answer for a claim outside the exercise' do
      expect(rounds.correct?(outside_claim, 'full_support')).to be false
    end

    it 'gives the claim\'s own feedback for a verdict' do
      expect(rounds.feedback(claim_b, 'contradicted')).to eq('B: contradicted')
    end

    it 'gives the shared line for "undetermined"' do
      expect(rounds.feedback(claim_c, 'undetermined')).to eq('Try another.')
    end

    it 'gives no feedback for a claim outside the exercise' do
      expect(rounds.feedback(outside_claim, 'undetermined')).to be_nil
    end

    it 'accepts a complete declaration' do
      expect(rounds.errors).to be_empty
    end

    it 'reports a claim missing feedback for a verdict' do
      declaration['rounds'][0]['claims'][1]['feedback'].delete('partial_support')
      expect(rounds.errors).to eq(['Article_B (revision 101) has no feedback for partial_support'])
    end

    it 'reports a correct verdict the form does not offer' do
      declaration['rounds'][1]['correct_verdict'] = 'mostly_supports'
      expect(rounds.errors).to include('round unsupported: mostly_supports is not a verdict')
    end

    it 'reports a claim offered in two rounds' do
      declaration['rounds'][1]['claims'] << declared('A', 101)
      expect(rounds.errors).to include('Article_A (revision 101) is in more than one round')
    end

    it 'reports missing "undetermined" feedback' do
      declaration.delete('undetermined_feedback')
      expect(rounds.errors).to include('undetermined_feedback is missing')
    end
  end
end
