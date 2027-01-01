# frozen_string_literal: true

require 'rails_helper'

# The exercise UI is the course SPA (served by courses#show); this controller
# only provides the flow's JSON and the slug-less entry funnel. These specs cover
# those: state (progress through the rounds), take (a claim of the current
# round), comments, annotated_article (the flagged revision with its harvested
# claims tagged) and entry.
describe 'Claim verification exercise', type: :request do
  let(:wiki) { Wiki.get_or_create(language: 'en', project: 'wikipedia') }
  let(:course) do
    create(:course, slug: 'School/Claims_2024', subject: 'Ecology', home_wiki: wiki)
  end
  let(:student) { create(:user, username: 'Otterfan', onboarded: true) }
  let(:article) do
    create(:article, wiki:, title: 'Sea otter', namespace: Article::Namespaces::MAINSPACE)
  end
  let(:flagged_rev) { 777 }

  # A claim pre-harvested from a same-subject course's flagged revision.
  let!(:pool_claim) do
    source_course = create(:course, slug: 'Old/Eco_2019', subject: 'Ecology')
    alert = create(:ai_edit_alert, course: source_course, article:, revision_id: flagged_rev,
                                   details: { article_title: 'Sea otter' })
    VerificationClaim.create!(wiki:, article:, article_title: 'Sea_otter', mw_rev_id: flagged_rev,
                              sentence: 'Sea otters use rocks as tools.', ref_id: 'cite_note-1',
                              source_url: 'https://example.com/otters', cite_text: 'Riedman 1990',
                              subject: 'Ecology', source_course:, alert:)
  end

  let(:revision_html) do
    <<~HTML
      <p>Sea otters use rocks as tools.<sup class="reference"><a href="#cite_note-1">[1]</a></sup></p>
      <ol class="references"><li id="cite_note-1"><span class="reference-text"><cite>
        <a class="external" href="https://example.com/otters">Riedman 1990</a></cite></span></li></ol>
    HTML
  end

  before do
    create(:courses_user, course:, user: student, role: CoursesUsers::Roles::STUDENT_ROLE)
    login_as student
  end

  # The exercise's rounds: two claims to choose from in the first, one in each
  # of the others. They come from a different revision than the pool claim, so
  # none of them is the pool claim (claims are matched by revision and
  # sentence).
  let(:claim_one) { round_claim('Sea otters use rocks as tools.') }
  let(:claim_two) { round_claim('Sea otters hold hands while sleeping.') }
  let(:claim_three) { round_claim('Sea otters are the largest weasels.') }
  let(:claim_four) { round_claim('Sea otters live only in Antarctica.') }

  def round_claim(sentence)
    VerificationClaim.create!(wiki:, article_title: 'Sea_otter', mw_rev_id: flagged_rev + 1,
                              sentence:, ref_id: 'cite_note-1', cite_text: 'Riedman 1990',
                              source_url: 'https://example.com/otters')
  end

  def finish_round(claim, round_key)
    VerificationClaimResponse.create!(
      user: student, course:, verification_claim: claim, round: round_key,
      answers: { 'source_access' => 'accessed', 'verdict' => 'full_support' },
      completed_at: Time.zone.now
    )
  end

  before { verification_rounds([claim_one, claim_two], [claim_three], [claim_four]) }

  describe 'GET state' do
    it 'shows the corrected houndshark wording while reusing the harvested claim' do
      real_verification_rounds
      original = 'The shapfin houndshark is a small costal shark species, with recorded ' \
                 'individuals reaching just over 1 m in total length.'
      displayed = 'The sharpfin houndshark is a small coastal shark species, with one recorded ' \
                  'individual reaching just over 1 m in total length.'
      shark = VerificationClaim.create!(wiki:, mw_rev_id: 1_351_414_249, sentence: original,
                                        cite_text: 'ICUN Red List of Threatened Species')
      VerificationClaimAssignment.create!(user: student, course:, verification_claim: shark)

      get "/courses/#{course.slug}/verify_claim/state"
      body = response.parsed_body
      choice = body['rounds'].first['claims'].find { |claim| claim['id'] == shark.id }
      expect(choice).to include('sentence' => displayed,
                                'cite_text' => include('IUCN Red List of Threatened Species'))
      expect(body['assignment']['claim']).to eq(choice)
      expect(shark.reload.sentence).to eq(original)
      expect(shark.cite_text).to start_with('ICUN')
    end

    it 'keeps the declared source on the picker and assignment after a harvest' do
      url = claim_one.source_url
      claim_one.update!(source_url: 'https://example.org/changed', cite_text: 'Changed citation')
      VerificationClaimAssignment.create!(user: student, course:, verification_claim: claim_one)
      get "/courses/#{course.slug}/verify_claim/state"
      body = response.parsed_body
      [body['assignment']['claim'], body['rounds'].first['claims'].first].each do |claim|
        expect(claim).to include('id' => claim_one.id, 'source_url' => url,
                                 'cite_text' => 'Riedman 1990')
      end
      expect(claim_one.reload.cite_text).to eq('Changed citation')
    end

    it 'lists the rounds and their claims, starting on the first' do
      get "/courses/#{course.slug}/verify_claim/state"
      body = response.parsed_body
      expect(body['rounds'].pluck('number')).to eq([1, 2, 3])
      expect(body['rounds'].first['claims'].pluck('id')).to eq([claim_one.id, claim_two.id])
      expect(body['rounds'].first['claims'].first['sentence']).to eq(claim_one.sentence)
      expect(body['current_round']).to eq(1)
      expect(body['complete']).to be(false)
      expect(body['assignment']).to be_nil
    end

    # The round's key says what kind of claim it holds, which is the answer.
    it 'does not say what kind of claim a round holds' do
      VerificationClaimAssignment.create!(user: student, course:, verification_claim: claim_two)
      finish_round(claim_one, 'supported')
      get "/courses/#{course.slug}/verify_claim/state"
      body = response.parsed_body
      expect(body['rounds'].first.keys).not_to include('key', 'round')
      expect(body['rounds'].first['response'].keys).not_to include('key', 'round')
    end

    it 'returns the claim taken in the current round, with the verdicts checked on it' do
      VerificationClaimAssignment.create!(user: student, course:, verification_claim: claim_one)
      response_record = VerificationClaimResponse.new(
        user: student, course:, verification_claim: claim_one, round: 'supported',
        answers: { 'source_access' => 'accessed', 'verdict' => 'unsupported' }
      )
      response_record.record_attempt('unsupported')
      response_record.save!
      get "/courses/#{course.slug}/verify_claim/state"
      body = response.parsed_body
      expect(body['assignment']['claim']['sentence']).to eq(claim_one.sentence)
      expect(body['response']['attempts'].pluck('verdict')).to eq(['unsupported'])
      expect(body['response']['correct']).to be(false)
      expect(body['response']['feedback']).to eq("Feedback on #{claim_one.id} for unsupported")
    end

    it 'moves on to the next round once one is done' do
      VerificationClaimAssignment.create!(user: student, course:, verification_claim: claim_one)
      finish_round(claim_one, 'supported')
      get "/courses/#{course.slug}/verify_claim/state"
      body = response.parsed_body
      expect(body['current_round']).to eq(2)
      expect(body['rounds'].first['done']).to be(true)
      expect(body['rounds'].first['response']['claim']['sentence']).to eq(claim_one.sentence)
      # The claim taken in the finished round is not the current round's.
      expect(body['assignment']).to be_nil
      expect(body['response']).to be_nil
    end

    it 'is complete once every round is done, and carries the comments' do
      VerificationClaimAssignment.create!(user: student, course:, verification_claim: claim_four,
                                          comments: 'Hard but useful.')
      finish_round(claim_one, 'supported')
      finish_round(claim_three, 'partial')
      finish_round(claim_four, 'unsupported')
      get "/courses/#{course.slug}/verify_claim/state"
      body = response.parsed_body
      expect(body['complete']).to be(true)
      expect(body['current_round']).to be_nil
      expect(body['comments']).to eq('Hard but useful.')
    end

    # A claim taken before the exercise had rounds starts the student afresh.
    it 'ignores a claim taken outside the rounds' do
      VerificationClaimAssignment.create!(user: student, course:, verification_claim: pool_claim)
      get "/courses/#{course.slug}/verify_claim/state"
      expect(response.parsed_body['assignment']).to be_nil
      expect(response.parsed_body['current_round']).to eq(1)
    end

    # The SPA renders the form from this rather than from anything it knows
    # itself, so the state has to carry the questions.
    it 'returns the questions the exercise asks' do
      get "/courses/#{course.slug}/verify_claim/state"
      steps = response.parsed_body['form']['steps']
      expect(steps.pluck('id')).to include('find_source', 'verify')
    end

    # Options the exercise no longer offers still go out, labelled and apart from
    # the offered ones, so a response recorded with one reads back correctly.
    it 'sends retired options labelled, separately from the offered ones' do
      get "/courses/#{course.slug}/verify_claim/state"
      questions = response.parsed_body['form']['steps'].flat_map { |step| step['questions'] }
      verdict = questions.find { |question| question['id'] == 'verdict' }
      expect(verdict['options'].pluck('value')).not_to include('mostly_supports')
      expect(verdict['retired_options'].pluck('value')).to include('mostly_supports')
      expect(verdict['retired_options'].pluck('label')).to all(start_with('Mostly'))
    end

    it 'is open to any signed-in user, even one not enrolled in the course' do
      outsider = create(:user, username: 'Outsider', onboarded: true)
      login_as outsider
      get "/courses/#{course.slug}/verify_claim/state"
      expect(response).to have_http_status(:ok)
      expect(response.parsed_body['rounds']).to be_present
    end
  end

  describe 'GET annotated_article' do
    before do
      allow(GetRevisionHtmlWithCitations).to receive(:new)
        .and_return(instance_double(GetRevisionHtmlWithCitations, html: revision_html))
    end

    it "serves the flagged revision's HTML with its harvested claims tagged" do
      get "/courses/#{course.slug}/verify_claim/annotated_article",
          params: { article_id: article.id, mw_rev_id: flagged_rev }
      body = response.parsed_body
      expect(body['mw_rev_id']).to eq(flagged_rev)
      expect(body['html']).to include('cv-claim')
      expect(body['html']).to include(%(data-claim-id="#{pool_claim.id}"))
    end
  end

  describe 'POST take' do
    it 'assigns a claim of the current round and returns it as the assignment' do
      post "/courses/#{course.slug}/verify_claim/take",
           params: { verification_claim_id: claim_two.id }
      assignment = response.parsed_body['assignment']
      expect(assignment['claim']['sentence']).to eq(claim_two.sentence)
      expect(VerificationClaimAssignment.find_by(user: student, course:).verification_claim)
        .to eq(claim_two)
    end

    it 'refuses a claim from a later round' do
      post "/courses/#{course.slug}/verify_claim/take",
           params: { verification_claim_id: claim_three.id }
      expect(response).to have_http_status(422)
      expect(VerificationClaimAssignment.where(user: student)).to be_empty
    end

    it 'refuses a claim from a round already done' do
      finish_round(claim_one, 'supported')
      post "/courses/#{course.slug}/verify_claim/take",
           params: { verification_claim_id: claim_two.id }
      expect(response).to have_http_status(422)
    end

    it 'refuses a claim that is in no round' do
      post "/courses/#{course.slug}/verify_claim/take",
           params: { verification_claim_id: pool_claim.id }
      expect(response).to have_http_status(422)
    end

    it 'returns the earlier response when coming back to a claim' do
      VerificationClaimResponse.create!(
        user: student, course:, verification_claim: claim_one, round: 'supported',
        answers: { 'source_access' => 'accessed', 'verdict' => 'undetermined' }
      )
      post "/courses/#{course.slug}/verify_claim/take",
           params: { verification_claim_id: claim_one.id }
      expect(response.parsed_body['response']['answers']['verdict']).to eq('undetermined')
    end

    it 'forbids taking a claim in a course the user is not enrolled in' do
      outsider = create(:user, username: 'Outsider', onboarded: true)
      login_as outsider
      post "/courses/#{course.slug}/verify_claim/take",
           params: { verification_claim_id: claim_one.id }
      expect(response).to have_http_status(:forbidden)
      expect(VerificationClaimAssignment.where(user: outsider)).to be_empty
    end

    it 'lets more than one student take the same claim (claims are not exclusive)' do
      post "/courses/#{course.slug}/verify_claim/take",
           params: { verification_claim_id: claim_one.id }
      other = create(:user, username: 'Otterfan2', onboarded: true)
      create(:courses_user, course:, user: other, role: CoursesUsers::Roles::STUDENT_ROLE)
      login_as other
      post "/courses/#{course.slug}/verify_claim/take",
           params: { verification_claim_id: claim_one.id }
      expect(VerificationClaimAssignment.where(verification_claim: claim_one).count).to eq(2)
    end
  end

  describe 'POST comments' do
    before do
      VerificationClaimAssignment.create!(user: student, course:, verification_claim: claim_one)
    end

    it 'stores the end-of-exercise comments on the assignment' do
      post "/courses/#{course.slug}/verify_claim/comments", params: { comments: ' Fun. ' }
      expect(response.parsed_body['comments']).to eq('Fun.')
      expect(VerificationClaimAssignment.find_by(user: student, course:).comments).to eq('Fun.')
    end

    it 'needs a claim to have been taken' do
      other = create(:user, username: 'Otterfan2', onboarded: true)
      create(:courses_user, course:, user: other, role: CoursesUsers::Roles::STUDENT_ROLE)
      login_as other
      post "/courses/#{course.slug}/verify_claim/comments", params: { comments: 'Fun.' }
      expect(response).to have_http_status(422)
    end

    it 'is forbidden for a user not enrolled in the course' do
      login_as create(:user, username: 'Outsider', onboarded: true)
      post "/courses/#{course.slug}/verify_claim/comments", params: { comments: 'Fun.' }
      expect(response).to have_http_status(:forbidden)
    end
  end

  describe 'GET entry (slug-less)' do
    it 'redirects to the inferred sole course exercise' do
      get '/verify_claim'
      expect(response).to redirect_to("/courses/#{course.slug}/verify_claim")
    end

    it 'shows a course picker when the student has several courses' do
      other = create(:course, slug: 'School/Other_2024', subject: 'History', home_wiki: wiki)
      create(:courses_user, course: other, user: student, role: CoursesUsers::Roles::STUDENT_ROLE)
      get '/verify_claim'
      expect(response.body).to include("/courses/#{course.slug}/verify_claim")
      expect(response.body).to include("/courses/#{other.slug}/verify_claim")
    end

    it 'redirects to the return_to course when the student has several courses' do
      other = create(:course, slug: 'Школа/Курс_(2026)', subject: 'History', home_wiki: wiki)
      create(:courses_user, course: other, user: student, role: CoursesUsers::Roles::STUDENT_ROLE)
      get '/verify_claim', params: { return_to: "/courses/#{other.slug}/home" }
      expect(response).to redirect_to("/courses/#{other.slug}/verify_claim")
    end
  end
end
