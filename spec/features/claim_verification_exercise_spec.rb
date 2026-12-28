# frozen_string_literal: true

require 'rails_helper'

# End-to-end of the exercise in the course SPA: three rounds, each a choice of
# claims, then finding the source and checking verdicts with feedback until the
# round is done, then the end of the exercise — all client-side, with no page
# reloads. The rounds are declared per spec (see
# spec/support/claim_verification_rounds.rb), so every claim's feedback reads
# "Feedback on <claim id> for <verdict>".
describe 'Claim verification exercise', type: :feature, js: true do
  let(:wiki) { Wiki.get_or_create(language: 'en', project: 'wikipedia') }
  let(:course) do
    create(:course, slug: 'School/Claims_2024', subject: 'Ecology', home_wiki: wiki,
                    start: 1.month.ago, end: 1.year.from_now)
  end
  let(:student) { create(:user, username: 'Otterfan', onboarded: true) }
  let(:article) do
    create(:article, wiki:, title: 'Sea_otter', mw_page_id: 567471,
                     namespace: Article::Namespaces::MAINSPACE)
  end
  let(:flagged_rev) { 2_998_441 } # the first revision of en:Sea otter
  let(:sentence) { 'Sea otters use rocks as tools to break open shellfish.' }

  # Round 1 offers two claims, rounds 2 and 3 one each.
  let(:other_first_claim) { round_claim('Sea otters hold hands while they sleep.') }
  let(:second_claim) { round_claim('Sea otters are the largest members of the weasel family.') }
  let(:third_claim) { round_claim('Sea otters live only in the Southern Ocean.') }

  def round_claim(text)
    VerificationClaim.create!(wiki:, article:, article_title: 'Sea_otter', mw_rev_id: flagged_rev,
                              sentence: text, ref_id: 'cite_note-1',
                              cite_text: 'Riedman & Estes 1990',
                              source_url: 'https://example.com/otters')
  end

  # The exercise's step headings, composed the way the app composes them, so
  # these pin the numbers rather than restating the copy. The pre-form step
  # names its copy directly; the form's steps keep theirs under `form`.
  def step_heading(number, name_key)
    I18n.t('claim_verification.step_heading',
           number:, name: I18n.t("claim_verification.#{name_key}"))
  end

  def claims_verified(verified)
    I18n.t('claim_verification.claims_verified', verified:, total: 3)
  end

  def verdict(value)
    I18n.t("claim_verification.form.verdict_options.#{value}")
  end

  def take_claim(text)
    within('.claim-verification-exercise__choice', text:) do
      click_button I18n.t('claim_verification.select_claim')
    end
    expect(page).to have_content(I18n.t('claim_verification.your_selected_claim'), wait: 10)
  end

  def check_verdict(value)
    choose verdict(value)
    click_button I18n.t('claim_verification.form.check_answer')
  end

  def feedback_for(claim, value)
    "Feedback on #{claim.id} for #{value}"
  end

  let(:first_claim) { VerificationClaim.find_by(sentence:) }

  before do
    course.campaigns << Campaign.first
    create(:courses_user, course:, user: student, role: CoursesUsers::Roles::STUDENT_ROLE)
    round_claim(sentence)
    verification_rounds([first_claim, other_first_claim], [second_claim], [third_claim])
    login_as student
  end

  it 'moves focus and the viewport to the new screen on a narrow display' do
    browser = page.driver.browser
    browser.execute_cdp('Emulation.setDeviceMetricsOverride', width: 390, height: 740,
                                                             deviceScaleFactor: 1, mobile: false)
    visit "/courses/#{course.slug}/verify_claim"
    take_claim(other_first_claim.sentence)
    expect(page).to have_css('.claim-verification-exercise h1:focus')
    expect(page.evaluate_script('document.activeElement.getBoundingClientRect().top'))
      .to be_between(0, 739)
    click_button I18n.t('claim_verification.choose_different_claim')
    expect(page).to have_css('h1:focus', text: I18n.t('claim_verification.exercise_heading'))
    click_button I18n.t('claim_verification.back_to_claim')
    expect(page).to have_css('h1:focus', text: I18n.t('claim_verification.your_selected_claim'))
  ensure
    browser.execute_cdp('Emulation.clearDeviceMetricsOverride')
  end

  it 'keeps each disagreement draft with its verdict' do
    visit "/courses/#{course.slug}/verify_claim"
    take_claim(sentence)
    choose I18n.t('claim_verification.form.source_access_options.accessed')
    check_verdict('unsupported')
    field = I18n.t('claim_verification.form.disagreement_label')
    fill_in field, with: 'The paper never mentions tools.'
    check_verdict('partial_support')
    expect(page).to have_field(field, with: '')
    expect(page).to have_button(I18n.t('claim_verification.form.submit_disagreement'),
                                disabled: true)
    check_verdict('unsupported')
    expect(page).to have_field(field, with: 'The paper never mentions tools.')
  end

  it 'opens the configured source when a sentence has two footnotes' do
    real_verification_rounds
    fields = ClaimVerification::Rounds.new.rounds.first.claims.first.attributes
    VerificationClaim.create!(fields.merge(wiki:, ref_id: 'cite_note-23',
                                           cite_text: 'Another study of art',
                                           source_url: 'https://example.org/other-study'))
    VerificationClaim.create!(fields.merge(wiki:))
    visit "/courses/#{course.slug}/verify_claim"
    take_claim(fields.fetch('sentence'))
    expect(page).to have_link(I18n.t('claim_verification.source_url'),
                              href: fields.fetch('source_url'))
    expect(page).to have_link(I18n.t('claim_verification.find_in_article'),
                              href: /##{Regexp.escape(fields.fetch('ref_id'))}\z/)
  end

  it 'goes through the three rounds with feedback on each verdict, with no page reloads' do
    # A timeline block assigning the exercise module, to verify that finishing
    # the last round marks it complete on the timeline without a reload.
    TrainingModule.load_all
    exercise_module = TrainingModule.find_by(slug: 'fact-verification-exercise')
    week = create(:week, course:)
    create(:block, week:, due_date: course.start + 1.week,
                   training_module_ids: [exercise_module.id])

    visit "/courses/#{course.slug}/verify_claim"

    # Round 1 opens with the introduction. The exercise names itself before it
    # says what to do, so the title is the page's h1 and the step an h2 — the
    # level every other step of the exercise uses. Only this round's claims are
    # offered.
    expect(page).to have_css('h2', text: step_heading(1, 'step_select_claim'), wait: 20)
    expect(page).to have_css('h1', text: I18n.t('claim_verification.exercise_heading'))
    expect(page).to have_content(I18n.t('claim_verification.intro_p1'))
    expect(page).to have_content(claims_verified(0))
    expect(page).to have_content(other_first_claim.sentence)
    expect(page).to have_no_content(second_claim.sentence)
    # Mark the window so we can prove the rest of the flow never triggers a reload.
    page.execute_script('window.cvSameDocument = true;')

    take_claim(sentence)
    expect(VerificationClaimAssignment.find_by(user: student, course:).verification_claim)
      .to eq(first_claim)

    # A student who can't get the source isn't left to end the exercise here:
    # saying so brings up a prompt with a second "choose a different claim"
    # button (the header has the first), which goes back to the round's
    # claims. Coming back restores the saved source answer and notes.
    expect(page).to have_content(step_heading(2, 'form.step_find_source'))
    nonexistent = I18n.t('claim_verification.form.source_access_options.nonexistent')
    choose nonexistent
    expect(page).to have_button(I18n.t('claim_verification.choose_different_claim'), count: 2)
    fill_in I18n.t('claim_verification.form.source_access_notes_label'), with: 'The DOI is dead.'
    within('.cv-form__prompt') { click_button I18n.t('claim_verification.choose_different_claim') }
    expect(page).to have_content(step_heading(1, 'step_select_claim'), wait: 10)
    # What they said about the source is kept for the claim they left.
    left = VerificationClaimResponse.find_by(user: student, verification_claim: first_claim)
    expect(left.answers).to eq('source_access' => 'nonexistent',
                               'source_access_notes' => 'The DOI is dead.')
    click_button "← #{I18n.t('claim_verification.back_to_claim')}"
    expect(page).to have_content(I18n.t('claim_verification.your_selected_claim'), wait: 10)
    expect(page).to have_checked_field(nonexistent)
    expect(page).to have_field(I18n.t('claim_verification.form.source_access_notes_label'),
                               with: 'The DOI is dead.')

    # With the source in hand, the verify step follows, with its worked
    # example; its screenshots link to the revisions pictured, and each case's
    # conclusion links the source it names.
    choose I18n.t('claim_verification.form.source_access_options.accessed')
    expect(page).to have_content(step_heading(3, 'form.step_verify'))
    within '.cv-example' do
      expect(page).to have_css('a[href*="oldid="]', count: 2)
      example = 'claim_verification.form.verification_example'
      expect(page).to have_link(I18n.t("#{example}.verified_source_link_text"),
                                href: %r{ocweekly\.com/})
    end

    # A wrong verdict gets its own feedback, which takes focus so a screen
    # reader reads it, and the chance to say why they disagree.
    check_verdict('unsupported')
    expect(page).to have_css('.cv-feedback', text: feedback_for(first_claim, 'unsupported'),
                                             wait: 10)
    expect(page.evaluate_script('document.activeElement.classList.contains("cv-feedback")'))
      .to be(true)
    expect(page).to have_field(I18n.t('claim_verification.form.disagreement_label'))
    expect(page).to have_no_button(I18n.t('application.next'))

    # Changing the verdict clears that feedback until the next check. "Unable
    # to determine" can't be disagreed with; it offers another claim instead.
    choose verdict('undetermined')
    expect(page).to have_no_css('.cv-feedback')
    click_button I18n.t('claim_verification.form.check_answer')
    expect(page).to have_css('.cv-feedback', text: 'Try another claim.', wait: 10)
    expect(page).to have_no_field(I18n.t('claim_verification.form.disagreement_label'))
    expect(page).to have_button(I18n.t('claim_verification.choose_different_claim'), count: 2)

    # The correct verdict finishes the round: the answers lock and "Next" moves on.
    check_verdict('full_support')
    expect(page).to have_css('.cv-feedback--complete',
                             text: feedback_for(first_claim, 'full_support'), wait: 10)
    expect(page).to have_field(verdict('full_support'), disabled: true)
    expect(page).to have_no_button(I18n.t('claim_verification.choose_different_claim'))
    # The claim counts as verified as soon as its round is done.
    expect(page).to have_content(claims_verified(1))
    click_button I18n.t('application.next')

    # Round 2 gets straight to its claims.
    expect(page).to have_content(claims_verified(1), wait: 10)
    expect(page).to have_no_content(I18n.t('claim_verification.intro_p1'))
    take_claim(second_claim.sentence)
    choose I18n.t('claim_verification.form.source_access_options.accessed')

    expect(page).to have_css('.cv-form__claim', text: second_claim.sentence)
    expect(page).to have_css('details.cv-example:not([open])')
    find('.cv-example summary').click
    expect(page).to have_css('.cv-example__case', count: 2)

    # Keeping a wrong verdict and saying why also finishes the round.
    check_verdict('full_support')
    expect(page).to have_css('.cv-feedback', text: feedback_for(second_claim, 'full_support'),
                                             wait: 10)
    fill_in I18n.t('claim_verification.form.disagreement_label'), with: 'Page 4 says exactly this.'
    click_button I18n.t('claim_verification.form.submit_disagreement')
    expect(page).to have_button(I18n.t('application.next'), wait: 10)
    expect(page).to have_content('Page 4 says exactly this.')
    expect(page).to have_css('.cv-feedback--complete:focus',
                             text: I18n.t('training_status.completed'))
    expect(page).to have_no_content(feedback_for(second_claim, 'full_support'))
    click_button I18n.t('application.next')

    expect(page).to have_content(claims_verified(2), wait: 10)
    take_claim(third_claim.sentence)
    choose I18n.t('claim_verification.form.source_access_options.accessed')
    check_verdict('unsupported')
    expect(page).to have_css('.cv-feedback--complete', wait: 10)
    click_button I18n.t('application.next')

    # The end: every round's claim and answers, then the comments box, asked
    # once here.
    expect(page).to have_content(claims_verified(3), wait: 10)
    expect(page).to have_css('.claim-verification-exercise__round',
                             text: I18n.t('training_status.completed'))
    expect(page).to have_css('label', text: I18n.t('course_applications.optional'))
    [sentence, second_claim.sentence, third_claim.sentence].each do |text|
      expect(page).to have_content(text)
    end
    fill_in I18n.t('claim_verification.form.other_comments_label'), with: 'Harder than it looks.'
    click_button I18n.t('claim_verification.form.save_comments')
    expect(page).to have_button(I18n.t('claim_verification.form.edit_response'), wait: 10)
    expect(page).to have_content('Harder than it looks.')

    first_response = VerificationClaimResponse.find_by(user: student,
                                                       verification_claim: first_claim)
    expect(first_response.attempts.pluck('verdict'))
      .to eq(%w[unsupported undetermined full_support])
    assignment = VerificationClaimAssignment.find_by(user: student, course:)
    expect(assignment).to be_complete
    expect(assignment.comments).to eq('Harder than it looks.')

    # Navigating (client-side) back to the timeline shows the exercise as
    # complete right away — finishing refreshed the timeline data.
    click_link 'Timeline'
    expect(page).to have_content('Status: Complete!', wait: 10)
    expect(page.evaluate_script('window.cvSameDocument')).to be(true)
  end

  it 'refreshes a stale tab without applying its verdict to a different claim' do
    visit "/courses/#{course.slug}/verify_claim"
    take_claim(sentence)
    choose I18n.t('claim_verification.form.source_access_options.accessed')
    other = open_new_window
    within_window other do
      visit "/courses/#{course.slug}/verify_claim"
      click_button I18n.t('claim_verification.choose_different_claim')
      take_claim(other_first_claim.sentence)
    end
    other.close

    expect(page).to have_content(sentence)
    check_verdict('full_support')
    expect(page).to have_css('.claim-verification-exercise__claim-text',
                             text: other_first_claim.sentence)
    expect(VerificationClaimResponse.where(user: student, course:)).to be_empty
  end

  it 'waits for a verdict after the student gains access to a skipped source' do
    visit "/courses/#{course.slug}/verify_claim"
    take_claim(sentence)
    choose I18n.t('claim_verification.form.source_access_options.inaccessible')
    within('.cv-form__prompt') { click_button I18n.t('claim_verification.choose_different_claim') }
    take_claim(sentence)
    choose I18n.t('claim_verification.form.source_access_options.accessed')
    expect(page).to have_field(verdict('full_support'))
    expect(page).to have_no_field(I18n.t('claim_verification.form.disagreement_label'))
    check_verdict('unsupported')
    expect(page).to have_field(I18n.t('claim_verification.form.disagreement_label'))
  end

  context 'when returning from the picker after a wrong verdict' do
    let(:accessed) { I18n.t('claim_verification.form.source_access_options.accessed') }
    let(:disagreement) { I18n.t('claim_verification.form.disagreement_label') }

    before do
      visit "/courses/#{course.slug}/verify_claim"
      take_claim(sentence)
      choose accessed
      check_verdict('unsupported')
      expect(page).to have_field(disagreement)
    end

    it 'keeps the checked verdict when the student just browsed other claims' do
      click_button I18n.t('claim_verification.choose_different_claim')
      click_button I18n.t('claim_verification.back_to_claim')
      expect(page).to have_checked_field(verdict('unsupported'))
      expect(page).to have_field(disagreement)
    end

    it 'requires a fresh check before disagreeing if the student skipped the source' do
      inaccessible = I18n.t('claim_verification.form.source_access_options.inaccessible')
      choose inaccessible
      within '.cv-form__prompt' do
        click_button I18n.t('claim_verification.choose_different_claim')
      end
      click_button I18n.t('claim_verification.back_to_claim')
      expect(page).to have_checked_field(inaccessible)
      choose accessed
      expect(page).to have_unchecked_field(verdict('unsupported'))
      expect(page).to have_no_field(disagreement)

      check_verdict('unsupported')
      fill_in disagreement, with: 'The source only mentions clams.'
      click_button I18n.t('claim_verification.form.submit_disagreement')
      expect(page).to have_button(I18n.t('application.next'))
    end
  end

  context 'with a Fall response to one of the new claims' do
    def resume_fall_response(value)
      VerificationClaimAssignment.create!(user: student, course:, verification_claim: first_claim)
      VerificationClaimResponse.create!(
        user: student, course:, verification_claim: first_claim,
        answers: { 'source_appropriate' => 'appropriate', 'meets_rs_policy' => 'generally_reliable',
                   'source_access' => 'accessed', 'verdict' => value, 'claim_location' => 'p. 4' }
      )
      visit "/courses/#{course.slug}/verify_claim"
      expect(page).to have_checked_field(verdict(value))
    end

    it 'lets the student check the same correct verdict' do
      resume_fall_response('full_support')
      click_button I18n.t('claim_verification.form.check_answer')
      expect(page).to have_css('.cv-feedback--complete')
      click_button I18n.t('application.next')
      expect(page).to have_content(second_claim.sentence)
    end

    it 'offers disagreement only after a new check and advances when the student disagrees' do
      resume_fall_response('unsupported')
      label = I18n.t('claim_verification.form.disagreement_label')
      expect(page).to have_no_field(label)
      click_button I18n.t('claim_verification.form.check_answer')
      fill_in label, with: 'Page 4 only mentions clams.'
      click_button I18n.t('claim_verification.form.submit_disagreement')
      click_button I18n.t('application.next')
      expect(page).to have_content(second_claim.sentence)
    end
  end

  it 'shows a student their own submitted response in a popover on the students tab' do
    TrainingModule.load_all
    exercise_module = TrainingModule.find_by(slug: 'fact-verification-exercise')
    week = create(:week, course:)
    create(:block, week:, due_date: course.start + 1.week,
                   training_module_ids: [exercise_module.id])
    claim = VerificationClaim.find_by(sentence:)
    VerificationClaimAssignment.create!(user: student, course:, verification_claim: claim)
    VerificationClaimResponse.create!(
      user: student, course:, verification_claim: claim,
      answers: {
        'source_appropriate' => 'appropriate',
        'meets_rs_policy' => 'generally_reliable',
        'source_access' => 'accessed',
        # A retired verdict: no longer offered, but a response recorded with it
        # must still read back with its label.
        'verdict' => 'mostly_supports',
        'claim_location' => 'chapter 3',
        'verification_notes' => 'The chapter describes tool use at length, but the shellfish ' \
                                'detail only appears in a figure caption, which took a while ' \
                                'to find because the scanned copy has no searchable text.',
        'other_comments' => 'Reference: https://example.com/very/long/unbroken/path/to/a/' \
                            'scanned/document/section-3-2-1#page=44&highlight=sea-otters'
      }
    )
    tmu = TrainingModulesUsers.create!(user: student, training_module_id: exercise_module.id,
                                       completed_at: Time.zone.now)
    tmu.mark_completion(true, course.id)
    tmu.save!

    # The student detail view's exercise listing: expanding the exercise row's
    # drawer reveals the submitted response as a popover — no navigation.
    details_path = "/courses/#{course.slug}/students/articles/Otterfan"
    visit details_path
    find('tr.students-exercise', wait: 20).click
    click_button I18n.t('claim_verification.form.submitted_heading'), wait: 10
    within '.cv-response-pop' do
      expect(page).to have_content(sentence)
      expect(page).to have_content('Riedman & Estes 1990')
      expect(page).to have_content(
        I18n.t('claim_verification.form.verdict_options.mostly_supports')
      )
      # An answer to a question since retired, recorded while it was asked.
      expect(page).to have_content('chapter 3')
    end
    # Long free-text answers wrap inside the popover rather than pushing it
    # off the right edge of the screen.
    fits_viewport = page.evaluate_script(
      'document.querySelector(".cv-response-pop .pop").getBoundingClientRect().right' \
      ' <= window.innerWidth'
    )
    expect(fits_viewport).to be(true)
    expect(page).to have_current_path(details_path, ignore_query: true)
  end

  it 'gives an instructor the exercise itself, and the submissions on their own page' do
    instructor = create(:user, username: 'Prof', onboarded: true)
    create(:courses_user, course:, user: instructor,
                          role: CoursesUsers::Roles::INSTRUCTOR_ROLE)
    claim = VerificationClaim.find_by(sentence:)
    VerificationClaimAssignment.create!(user: student, course:, verification_claim: claim)
    VerificationClaimResponse.create!(
      user: student, course:, verification_claim: claim,
      answers: { 'source_appropriate' => 'appropriate',
                 'meets_rs_policy' => 'generally_reliable',
                 'source_access' => 'accessed', 'verdict' => 'contradicted',
                 'other_comments' => 'The source says the opposite.' }
    )
    # A second student who has taken a claim but not submitted.
    slow_student = create(:user, username: 'Slowpoke', onboarded: true)
    create(:courses_user, course:, user: slow_student, role: CoursesUsers::Roles::STUDENT_ROLE)
    VerificationClaimAssignment.create!(user: slow_student, course:, verification_claim: claim)
    # courses#show verifies an instructor's OAuth edit credentials.
    stub_token_request
    login_as instructor

    # /verify_claim is the exercise for instructors too.
    visit "/courses/#{course.slug}/verify_claim"
    expect(page).to have_content(step_heading(1, 'step_select_claim'), wait: 20)

    # The submissions live on their own page (a full-page load must work too).
    # With the exercise not on the timeline, the Assignments tab doesn't track
    # it, so this is the list of every submission rather than the tab's grader.
    visit "/courses/#{course.slug}/verify_claim/responses"
    expect(page).to have_content(I18n.t('claim_verification.responses.heading'), wait: 20)
    expect(page).to have_content('Otterfan')
    expect(page).to have_content(sentence)
    # The card shows the claim's citation and source as the student saw them,
    # so the answers can be checked against them.
    within '.cv-response-card', match: :first do
      expect(page).to have_content('Riedman & Estes 1990')
      expect(page).to have_link(I18n.t('claim_verification.source_url'),
                                href: 'https://example.com/otters')
      expect(page).to have_link(I18n.t('claim_verification.find_in_article'),
                                href: %r{/w/index\.php\?oldid=#{flagged_rev}#cite_note-1})
    end
    expect(page).to have_content(I18n.t('claim_verification.form.verdict_options.contradicted'))
    expect(page).to have_content('The source says the opposite.')
    expect(page).to have_content(I18n.t('claim_verification.responses.pending_heading'))
    expect(page).to have_content('Slowpoke')

    # The ?student= deep link (used from the student detail view) narrows the
    # page to one student; the return link restores the full list.
    visit "/courses/#{course.slug}/verify_claim/responses?student=Otterfan"
    expect(page).to have_content('Otterfan', wait: 20)
    expect(page).to have_no_content('Slowpoke')
    click_link "← #{I18n.t('claim_verification.responses.heading')}"
    expect(page).to have_content('Slowpoke', wait: 10)
  end

  it 'shows an instructor how each round went, every verdict checked, and the comments' do
    instructor = create(:user, username: 'Prof', onboarded: true)
    create(:courses_user, course:, user: instructor,
                          role: CoursesUsers::Roles::INSTRUCTOR_ROLE)
    finished = VerificationClaimResponse.new(
      user: student, course:, verification_claim: first_claim, round: 'supported',
      answers: { 'source_access' => 'accessed', 'verdict' => 'full_support' },
      completed_at: Time.zone.now
    )
    finished.record_attempt('unsupported')
    finished.record_attempt('full_support')
    finished.save!
    disagreed = VerificationClaimResponse.new(
      user: student, course:, verification_claim: second_claim, round: 'partial',
      answers: { 'source_access' => 'accessed', 'verdict' => 'full_support',
                 'disagreement' => 'Page 4 says exactly this.' },
      completed_at: Time.zone.now
    )
    disagreed.record_attempt('full_support')
    disagreed.save!
    # A claim in round 1 the student left, unable to get its source.
    VerificationClaimResponse.create!(
      user: student, course:, verification_claim: other_first_claim, round: 'supported',
      answers: { 'source_access' => 'inaccessible', 'source_access_notes' => 'Paywalled.' }
    )
    VerificationClaimAssignment.create!(user: student, course:, verification_claim: third_claim,
                                        comments: 'Harder than it looks.')
    stub_token_request
    login_as instructor

    visit "/courses/#{course.slug}/verify_claim/responses"
    expect(page).to have_content(I18n.t('claim_verification.responses.heading'), wait: 20)
    within('.cv-response-card', text: other_first_claim.sentence) do
      expect(page).to have_content(I18n.t('claim_verification.responses.outcome_skipped'))
      expect(page).to have_content('Paywalled.')
    end
    cards = all('.cv-response-card', minimum: 2)
    within cards[0] do
      expect(page).to have_content(I18n.t('claim_verification.round_progress', number: 1, total: 3))
      expect(page).to have_css('.cv-round-outcome__status--correct',
                               text: I18n.t('claim_verification.responses.outcome_correct'))
      expect(page).to have_css('.cv-round-outcome__attempts li', count: 2)
      expect(all('.cv-round-outcome__attempts li').map(&:text))
        .to eq([verdict('unsupported'), verdict('full_support')])
    end
    within cards[1] do
      expect(page).to have_content(I18n.t('claim_verification.responses.outcome_disagreed'))
      expect(page).to have_css('.cv-round-outcome__feedback',
                               text: feedback_for(second_claim, 'full_support'))
      expect(page).to have_content(I18n.t('claim_verification.form.disagreement_label'))
      expect(page).to have_content('Page 4 says exactly this.')
    end
    # The label is a small-caps eyebrow (text-transform), hence the regexp.
    within '.cv-exercise-comments' do
      label = I18n.t('claim_verification.form.other_comments_label')
      expect(page).to have_css('h3', text: /#{Regexp.escape(label)}/i)
      expect(page).to have_content('Harder than it looks.')
    end
  end

  # With the exercise on the timeline, the Assignments tab tracks it, so the
  # timeline's "Student responses" link opens that tab's grader: one student at
  # a time, with everyone's status in the list beside them.
  it 'grades the responses one student at a time in the Assignments tab' do
    TrainingModule.load_all
    exercise_module = TrainingModule.find_by(slug: 'fact-verification-exercise')
    week = create(:week, course:)
    create(:block, week:, due_date: course.start + 1.week,
                   training_module_ids: [exercise_module.id])
    instructor = create(:user, username: 'Prof', onboarded: true)
    create(:courses_user, course:, user: instructor,
                          role: CoursesUsers::Roles::INSTRUCTOR_ROLE)
    claim = VerificationClaim.find_by(sentence:)
    VerificationClaimAssignment.create!(user: student, course:, verification_claim: claim)
    VerificationClaimResponse.create!(
      user: student, course:, verification_claim: claim,
      answers: { 'source_appropriate' => 'appropriate',
                 'meets_rs_policy' => 'generally_reliable',
                 'source_access' => 'accessed', 'verdict' => 'contradicted',
                 'other_comments' => 'The source says the opposite.' }
    )
    # A student who has taken the claim but not submitted.
    slow_student = create(:user, username: 'Slowpoke', onboarded: true)
    create(:courses_user, course:, user: slow_student, role: CoursesUsers::Roles::STUDENT_ROLE)
    VerificationClaimAssignment.create!(user: slow_student, course:, verification_claim: claim)
    stub_token_request
    login_as instructor

    # It opens at the first student: their claim, its source and their answers.
    visit "/courses/#{course.slug}/verify_claim/responses"
    expect(page).to have_current_path(
      "/courses/#{course.slug}/assignments/exercise-fact-verification-exercise/Otterfan", wait: 20
    )
    within '.assignments-tab__student' do
      expect(page).to have_content(sentence, wait: 10)
      expect(page).to have_content('Riedman & Estes 1990')
      expect(page).to have_content(I18n.t('claim_verification.form.verdict_options.contradicted'))
    end

    # The next student hasn't submitted: their status says so, and the claim
    # they're working on shows without any answers.
    click_button "#{I18n.t('articles.next')} →"
    within '.student.selected' do
      expect(page).to have_content('Slowpoke', wait: 10)
      expect(page).to have_content(I18n.t('lti.assignment_view.status.in_progress'))
    end
    within '.assignments-tab__student' do
      expect(page).to have_content('Riedman & Estes 1990', wait: 10)
      expect(page).to have_no_content(I18n.t('claim_verification.form.submitted_heading'))
    end
  end

  it 'tells a non-enrolled user they must enroll, and does not assign the claim' do
    outsider = create(:user, username: 'Interloper', onboarded: true)
    login_as outsider

    visit "/courses/#{course.slug}/verify_claim"
    expect(page).to have_content(step_heading(1, 'step_select_claim'), wait: 20)
    within('.claim-verification-exercise__choice', text: sentence) do
      click_button I18n.t('claim_verification.select_claim')
    end

    # The take is rejected (not enrolled): the message explains why, and the
    # view stays on the round's claims.
    expect(page).to have_content(I18n.t('claim_verification.take_not_enrolled'), wait: 10)
    expect(page).to have_no_content(I18n.t('claim_verification.your_selected_claim'))
    expect(VerificationClaimAssignment.find_by(user: outsider, course:)).to be_nil
  end

  it 'tells an instructor in "View as student" that taking a claim is blocked' do
    instructor = create(:user, username: 'Prof', onboarded: true)
    create(:courses_user, course:, user: instructor,
                          role: CoursesUsers::Roles::INSTRUCTOR_ROLE)
    # courses#show verifies an instructor's OAuth edit credentials.
    stub_token_request
    login_as instructor

    visit "/courses/#{course.slug}"
    within('.module.actions') { click_button I18n.t('courses.view_as_student') }
    expect(page).to have_css('nav [role="switch"][aria-checked="true"]')

    visit "/courses/#{course.slug}/verify_claim"
    expect(page).to have_content(step_heading(1, 'step_select_claim'), wait: 20)
    within('.claim-verification-exercise__choice', text: sentence) do
      click_button I18n.t('claim_verification.select_claim')
    end

    # The take is blocked before it's sent, so it isn't the not-enrolled refusal.
    expect(page).to have_content(I18n.t('courses.student_view_action_blocked'), wait: 10)
    expect(page).to have_no_content(I18n.t('claim_verification.take_not_enrolled'))
    expect(VerificationClaimAssignment.find_by(user: instructor, course:)).to be_nil
  end
end
