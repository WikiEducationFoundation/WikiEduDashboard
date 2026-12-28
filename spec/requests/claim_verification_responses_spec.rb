# frozen_string_literal: true

require 'rails_helper'

# Checking verdicts in the claim-verification exercise's rounds (check, and
# disagree with the feedback on a wrong verdict; finishing the last round
# completes the exercise's training module) and the instructor-facing listing
# of everyone's responses (index).
describe 'Claim verification responses', type: :request do
  let(:wiki) { Wiki.get_or_create(language: 'en', project: 'wikipedia') }
  let(:course) { create(:course, slug: 'School/Claims_2024', home_wiki: wiki) }
  let(:student) { create(:user, username: 'Otterfan') }
  let(:claim) do
    VerificationClaim.create!(wiki:, article_title: 'Sea_otter', mw_rev_id: 777,
                              ref_id: 'cite_note-1',
                              sentence: 'Sea otters use rocks as tools.',
                              context: 'Sea otters use rocks as tools. They eat urchins.',
                              cite_text: 'Riedman 1990',
                              source_url: 'https://example.com/otters')
  end

  # A complete path through the exercise: every required question answered,
  # taking the branch where the student got hold of the source.
  let(:accessed_answers) do
    { source_access: 'accessed', verdict: 'partial_support' }
  end

  before do
    create(:courses_user, course:, user: student, role: CoursesUsers::Roles::STUDENT_ROLE)
  end

  describe 'checking verdicts' do
    # Three rounds: the claim above is the first round's (the source fully
    # supports it), then one claim each that it partly supports and doesn't.
    let(:partial_claim) { VerificationClaim.create!(wiki:, sentence: 'Otters juggle.') }
    let(:unsupported_claim) { VerificationClaim.create!(wiki:, sentence: 'Otters fly.') }
    let(:exercise_module) do
      # Training modules survive database cleaning, so the real module may
      # already be loaded from another suite's TrainingModule.load_all.
      TrainingModule.find_by(slug: 'fact-verification-exercise') ||
        TrainingModule.create!(slug: 'fact-verification-exercise', name: 'Fact verification',
                               kind: TrainingModule::Kinds::EXERCISE,
                               settings: { 'exercise_path' => 'verify_claim' })
    end

    def check(verdict, claim_id: claim.id, **answers)
      post "/courses/#{course.slug}/verify_claim/check",
           params: { verification_claim_id: claim_id, source_access: 'accessed',
                     verdict:, **answers }
    end

    def disagree(text, claim_id: claim.id)
      post "/courses/#{course.slug}/verify_claim/disagree",
           params: { verification_claim_id: claim_id, disagreement: text }
    end

    def take(claim)
      post "/courses/#{course.slug}/verify_claim/take",
           params: { verification_claim_id: claim.id }
    end

    def stored(claim = self.claim)
      VerificationClaimResponse.find_by(user: student, course:, verification_claim: claim)
    end

    def module_completed?
      TrainingModulesUsers.find_by(user: student, training_module_id: exercise_module.id)
                          &.completed_at.present?
    end

    before do
      verification_rounds([claim], [partial_claim], [unsupported_claim])
      exercise_module
      login_as student
    end

    it 'needs a claim taken in the current round' do
      check('full_support')
      expect(response.status).to eq(422)
    end

    context 'with the first round\'s claim taken' do
      before { take(claim) }

      it 'finishes the round on the correct verdict, with its feedback' do
        check('full_support')
        body = response.parsed_body
        expect(body['response']['correct']).to be(true)
        expect(body['response']['feedback']).to eq("Feedback on #{claim.id} for full_support")
        expect(body['response']['round_number']).to eq(1)
        expect(body['exercise_complete']).to be(false)
        expect(stored).to be_done
        expect(stored.round).to eq('supported')
      end

      it 'leaves the round open on a wrong verdict, with that verdict\'s feedback' do
        check('unsupported')
        body = response.parsed_body
        expect(body['response']['correct']).to be(false)
        expect(body['response']['feedback']).to eq("Feedback on #{claim.id} for unsupported")
        expect(stored).not_to be_done
      end

      it 'gives the shared feedback for "unable to determine", which never finishes a round' do
        check('undetermined')
        expect(response.parsed_body['response']['feedback']).to eq('Try another claim.')
        expect(stored).not_to be_done
      end

      it 'keeps every verdict checked, in order, on one response' do
        check('contradicted')
        check('partial_support')
        check('full_support')
        expect(VerificationClaimResponse.where(user: student, course:).count).to eq(1)
        expect(stored.attempts.pluck('verdict'))
          .to eq(%w[contradicted partial_support full_support])
        expect(stored.answer('verdict')).to eq('full_support')
      end

      it 'refuses to check once the round is done' do
        check('full_support')
        check('unsupported')
        expect(response.status).to eq(422)
        expect(stored.attempts.length).to eq(1)
      end

      it 'stores only the answers the student\'s path asked' do
        check('full_support', claim_location: 'p. 44', disagreement: 'Sneaky.')
        expect(stored.answers).to eq('source_access' => 'accessed', 'verdict' => 'full_support')
      end

      it 'refuses a check with no verdict' do
        post "/courses/#{course.slug}/verify_claim/check",
             params: { verification_claim_id: claim.id, source_access: 'inaccessible' }
        expect(response.status).to eq(422)
        expect(stored).to be_nil
      end

      it 'finishes the round on a wrong verdict once the student says why they disagree' do
        check('partial_support')
        disagree('The source does say so, on page 4.')
        body = response.parsed_body
        expect(body['response']['answers']['disagreement'])
          .to eq('The source does say so, on page 4.')
        expect(stored).to be_done
        expect(stored.answer('verdict')).to eq('partial_support')
      end

      it 'refuses a disagreement with a correct verdict' do
        check('full_support')
        disagree('I disagree anyway.')
        expect(response.status).to eq(422)
      end

      it 'refuses a disagreement with "unable to determine"' do
        check('undetermined')
        disagree('I could not tell.')
        expect(response.status).to eq(422)
        expect(stored).not_to be_done
      end

      it 'refuses an empty disagreement' do
        check('unsupported')
        disagree('  ')
        expect(response.status).to eq(422)
        expect(stored).not_to be_done
      end

      it 'refuses a disagreement before any verdict' do
        disagree('Nothing to disagree with.')
        expect(response.status).to eq(422)
      end

      it 'requires a fresh check before a student can disagree with a Fall answer' do
        VerificationClaimResponse.create!(user: student, course:, verification_claim: claim,
                                          answers: accessed_answers.stringify_keys)
        disagree('Page 4.')
        expect(response).to have_http_status(422)
        expect(stored).not_to be_done
        expect(stored).to be_legacy
      end

      it 'rejects a check that does not identify the displayed claim' do
        post "/courses/#{course.slug}/verify_claim/check", params: accessed_answers
        expect(response).to have_http_status(:conflict)
        expect(stored).to be_nil
      end

      it 'does not complete the exercise before the last round' do
        check('full_support')
        expect(module_completed?).to be(false)
      end
    end

    it 'completes the exercise and its training module when the last round is done' do
      take(claim)
      check('full_support')
      take(partial_claim)
      check('unsupported', claim_id: partial_claim.id)
      disagree('It is all in there.', claim_id: partial_claim.id)
      take(unsupported_claim)
      check('unsupported', claim_id: unsupported_claim.id)
      expect(response.parsed_body['exercise_complete']).to be(true)
      expect(VerificationClaimAssignment.find_by(user: student, course:)).to be_complete
      tmu = TrainingModulesUsers.find_by(user: student, training_module_id: exercise_module.id)
      expect(tmu.completed_at).to be_present
      expect(tmu.flags[course.id][:marked_complete]).to eq(true)
    end

    it 'lets a student switch claims within a round, keeping each claim\'s verdicts' do
      other_claim = VerificationClaim.create!(wiki:, sentence: 'Otters purr.')
      verification_rounds([claim, other_claim], [partial_claim], [unsupported_claim])
      take(claim)
      check('undetermined')
      take(other_claim)
      check('full_support', claim_id: other_claim.id)
      expect(stored(claim).attempts.pluck('verdict')).to eq(['undetermined'])
      expect(stored(other_claim)).to be_done
    end

    context 'when another tab has switched claims' do
      let(:other_claim) { VerificationClaim.create!(wiki:, sentence: 'Otters purr.') }

      before do
        verification_rounds([claim, other_claim])
        take(claim)
        take(other_claim)
        check('unsupported', claim_id: other_claim.id)
      end

      it 'does not finish the new claim with a disagreement about the old one' do
        disagree('Page 4.')
        expect(response).to have_http_status(:conflict)
        expect(stored(other_claim)).not_to be_done
      end

      it 'does not overwrite the new claim when skipping the old one' do
        post "/courses/#{course.slug}/verify_claim/skip",
             params: { verification_claim_id: claim.id, source_access: 'inaccessible' }
        expect(response).to have_http_status(:conflict)
        expect(stored(other_claim).answer('verdict')).to eq('unsupported')
      end
    end

    context 'when recording training credit fails' do
      before do
        verification_rounds([claim])
        take(claim)
        allow(TrainingModulesUsers).to receive(:create_or_find_by!)
          .and_raise(ActiveRecord::StatementInvalid)
      end

      def retry_completion
        expect(response).to have_http_status(:internal_server_error)
        expect(VerificationClaimAssignment.find_by(user: student, course:)).not_to be_complete
        allow(TrainingModulesUsers).to receive(:create_or_find_by!).and_call_original
        yield
        expect(response.parsed_body['exercise_complete']).to be(true)
        expect(module_completed?).to be(true)
      end

      it 'rolls back the correct verdict so it can be checked again' do
        check('full_support')
        expect(stored).to be_nil
        retry_completion { check('full_support') }
        expect(stored.attempts.length).to eq(1)
      end

      it 'rolls back the disagreement and preserves the earlier check for retry' do
        check('unsupported')
        disagree('Page 4.')
        expect(stored).not_to be_done
        expect(stored.answer('disagreement')).to be_nil
        retry_completion { disagree('Page 4.') }
      end
    end

    describe 'leaving a claim for another' do
      def skip(**answers)
        post "/courses/#{course.slug}/verify_claim/skip",
             params: { verification_claim_id: claim.id, **answers }
      end

      before { take(claim) }

      it 'keeps what the student said about a source they could not get' do
        skip(source_access: 'nonexistent', source_access_notes: 'The DOI goes nowhere.')
        expect(response.status).to eq(204)
        expect(stored.answers).to eq('source_access' => 'nonexistent',
                                     'source_access_notes' => 'The DOI goes nowhere.')
        expect(stored.round).to eq('supported')
        expect(stored).not_to be_done
      end

      it 'records only the find-the-source answers' do
        skip(source_access: 'inaccessible', verdict: 'full_support', disagreement: 'No.')
        expect(stored.answers).to eq('source_access' => 'inaccessible')
        expect(stored.attempts).to be_empty
      end

      it 'keeps the verdicts already checked on the claim' do
        check('unsupported')
        skip(source_access: 'inaccessible')
        expect(stored.attempts.pluck('verdict')).to eq(['unsupported'])
        expect(stored.answers).to eq('source_access' => 'inaccessible')
      end

      it 'leaves a Fall submission intact when the student skips without checking a verdict' do
        answers = accessed_answers.stringify_keys.merge('claim_location' => 'p. 4',
                                                        'other_comments' => 'See the appendix.')
        fall = VerificationClaimResponse.create!(user: student, course:, verification_claim: claim,
                                                 answers:)

        skip(source_access: 'inaccessible', source_access_notes: 'Now behind a paywall.')

        expect(response).to have_http_status(:no_content)
        expect(fall.reload).to be_legacy
        expect(fall.answers).to eq(answers)
      end

      # The client saves only when the source couldn't be had; a source in
      # hand needs a verdict, so this is a hand-crafted request.
      it 'refuses a source the student says they got, with no verdict' do
        skip(source_access: 'accessed')
        expect(response.status).to eq(422)
        expect(stored).to be_nil
      end

      it 'refuses once the claim\'s round is done' do
        check('full_support')
        skip(source_access: 'inaccessible')
        expect(response.status).to eq(422)
        expect(stored.answers['source_access']).to eq('accessed')
      end
    end

    it 'is forbidden for a signed-in user not enrolled in the course' do
      login_as create(:user, username: 'Interloper')
      check('full_support')
      expect(response.status).to eq(403)
      disagree('Hmm.')
      expect(response.status).to eq(403)
    end
  end

  describe 'GET responses' do
    let(:instructor) { create(:user, username: 'Prof') }

    before do
      create(:courses_user, course:, user: instructor,
                            role: CoursesUsers::Roles::INSTRUCTOR_ROLE, real_name: 'Ada Prof')
      VerificationClaimAssignment.create!(user: student, course:, verification_claim: claim)
      VerificationClaimResponse.create!(user: student, course:, verification_claim: claim,
                                        answers: accessed_answers.stringify_keys)
      # A second student who has taken a claim but not submitted.
      pending_student = create(:user, username: 'Slowpoke')
      create(:courses_user, course:, user: pending_student,
                            role: CoursesUsers::Roles::STUDENT_ROLE)
      VerificationClaimAssignment.create!(user: pending_student, course:,
                                          verification_claim: claim)
    end

    it 'lists responses and pending students for an instructor' do
      login_as instructor
      get "/courses/#{course.slug}/verify_claim/responses.json"
      expect(response.status).to eq(200)
      submitted = response.parsed_body['responses']
      expect(submitted.length).to eq(1)
      expect(submitted.first['username']).to eq('Otterfan')
      expect(submitted.first['answers']['verdict']).to eq('partial_support')
      expect(submitted.first['claim']['sentence']).to eq(claim.sentence)
      expect(response.parsed_body['pending'].first['username']).to eq('Slowpoke')
      # A pending claim comes with its source too, for the grader.
      expect(response.parsed_body['pending'].first['claim']['cite_text']).to eq('Riedman 1990')
    end

    # Answers are checked against the claim as the student saw it — the
    # citation (which the source questions are answered from alone), the
    # paragraph around the claim, and the article at the flagged revision.
    it 'carries each response\'s claim as the student saw it' do
      login_as instructor
      get "/courses/#{course.slug}/verify_claim/responses.json"
      expect(response.parsed_body['responses'].first['claim']).to include(
        'cite_text' => 'Riedman 1990',
        'context' => 'Sea otters use rocks as tools. They eat urchins.',
        'source_url' => 'https://example.com/otters',
        'article_url' => 'https://en.wikipedia.org/w/index.php?oldid=777#cite_note-1',
        'article_title' => 'Sea otter'
      )
    end

    # The instructor view renders each response as the questions the student
    # answered, so the listing has to carry the questions themselves.
    it 'sends the exercise questions alongside the responses' do
      login_as instructor
      get "/courses/#{course.slug}/verify_claim/responses.json"
      questions = response.parsed_body['form']['steps'].flat_map { |step| step['questions'] }
      expect(questions.pluck('id')).to include(*VerificationClaimResponse.last.answers.keys)
    end

    it 'keeps an older submission’s own citation when its claim is in the new rounds' do
      verification_rounds([claim])
      claim.update!(cite_text: 'Original submission citation')
      login_as instructor
      get "/courses/#{course.slug}/verify_claim/responses.json"
      expect(response.parsed_body['responses'].first['claim']['cite_text'])
        .to eq('Original submission citation')
    end

    it 'marks a response from before the rounds as legacy, with nothing about rounds' do
      login_as instructor
      get "/courses/#{course.slug}/verify_claim/responses.json"
      legacy = response.parsed_body['responses'].first
      expect(legacy['legacy']).to be(true)
      expect(legacy.keys).not_to include('attempts', 'correct', 'feedback', 'round_number')
    end

    context 'with responses in the rounds' do
      before do
        verification_rounds([claim])
        response_record = VerificationClaimResponse.find_by(user: student, course:)
        response_record.update!(round: 'supported', completed_at: Time.zone.now,
                                answers: { 'source_access' => 'accessed',
                                           'verdict' => 'full_support' })
        response_record.record_attempt('unsupported')
        response_record.record_attempt('full_support')
        response_record.save!
        VerificationClaimAssignment.find_by(user: student, course:)
                                   .update!(comments: 'Harder than it looks.')
        login_as instructor
        get "/courses/#{course.slug}/verify_claim/responses.json"
      end

      it 'shows instructors the same configured source even if the harvest changes' do
        claim.update!(source_url: 'https://example.org/new-source')
        get "/courses/#{course.slug}/verify_claim/responses.json"
        expect(response.parsed_body['responses'].first['claim']['source_url'])
          .to eq('https://example.com/otters')
      end

      it 'says how each round went, with every verdict checked' do
        listed = response.parsed_body['responses'].first
        expect(listed).to include('legacy' => false, 'round_number' => 1, 'correct' => true)
        expect(listed['attempts'].pluck('verdict')).to eq(%w[unsupported full_support])
        expect(response.parsed_body['round_count']).to eq(1)
      end

      it 'lists the end-of-exercise comments of the students who left any' do
        expect(response.parsed_body['comments']).to contain_exactly(
          include('username' => 'Otterfan', 'comments' => 'Harder than it looks.')
        )
      end
    end

    context 'with a claim the student left for another' do
      let(:left_claim) { VerificationClaim.create!(wiki:, sentence: 'Otters purr.') }

      before do
        verification_rounds([claim, left_claim])
        VerificationClaimResponse.create!(
          user: student, course:, verification_claim: left_claim, round: 'supported',
          answers: { 'source_access' => 'nonexistent', 'source_access_notes' => 'No DOI.' }
        )
        VerificationClaimResponse.find_by(user: student, verification_claim: claim)
                                 .update!(round: 'supported')
        login_as instructor
        get "/courses/#{course.slug}/verify_claim/responses.json"
      end

      it 'marks it skipped, unlike the claim they are working on now' do
        skipped = response.parsed_body['responses'].to_h do |listed|
          [listed['claim']['sentence'], listed['skipped']]
        end
        expect(skipped).to eq('Otters purr.' => true, claim.sentence => false)
      end
    end

    it 'resolves the question copy server-side' do
      login_as instructor
      get "/courses/#{course.slug}/verify_claim/responses.json"
      first_step = response.parsed_body['form']['steps'].reject { |step| step['retired'] }.first
      expect(first_step['heading']).to start_with('Step 2:')
    end

    it 'counts a student as pending again once they take a new claim' do
      other_claim = VerificationClaim.create!(wiki:, sentence: 'Another claim.')
      VerificationClaimAssignment.find_by(user: student, course:)
                                 .update!(verification_claim: other_claim)
      login_as instructor
      get "/courses/#{course.slug}/verify_claim/responses.json"
      # The earlier response still shows, and the fresh claim shows as pending.
      expect(response.parsed_body['responses'].pluck('username')).to include('Otterfan')
      expect(response.parsed_body['pending'].pluck('username'))
        .to contain_exactly('Otterfan', 'Slowpoke')
    end

    it 'gives a student only their own responses and pending claims' do
      login_as student
      get "/courses/#{course.slug}/verify_claim/responses.json"
      expect(response.status).to eq(200)
      expect(response.parsed_body['responses'].pluck('username')).to eq(['Otterfan'])
      # Slowpoke's taken-but-unsubmitted claim is not theirs to see.
      expect(response.parsed_body['pending']).to be_empty
      expect(response.parsed_body['comments']).to be_empty
    end

    it 'is forbidden for a signed-in user with no role in the course' do
      outsider = create(:user, username: 'Interloper')
      login_as outsider
      get "/courses/#{course.slug}/verify_claim/responses.json"
      expect(response.status).to eq(403)
    end

    it 'is allowed for admins not enrolled in the course' do
      admin = create(:admin)
      login_as admin
      get "/courses/#{course.slug}/verify_claim/responses.json"
      expect(response.status).to eq(200)
    end
  end
end
