# frozen_string_literal: true

require 'rails_helper'

# Checking a verdict in the Fact Verification exercise, with Orca listening.
# The feedback appears below the verdict and takes focus (it has no live
# region), so a screen reader user hears it once, as soon as it arrives.
# Run with bin/screen-reader-spec; other runs leave it out.
describe 'Fact Verification feedback, used with a screen reader',
         type: :feature, js: true, screen_reader: true do
  let(:wiki) { Wiki.get_or_create(language: 'en', project: 'wikipedia') }
  let(:course) do
    create(:course, slug: 'School/Claims_2027', home_wiki: wiki,
                    start: 1.month.ago, end: 1.year.from_now)
  end
  let(:student) { create(:user, username: 'Otterfan', onboarded: true) }
  let(:article) do
    create(:article, wiki:, title: 'Sea_otter', mw_page_id: 567471,
                     namespace: Article::Namespaces::MAINSPACE)
  end
  let(:claim) do
    VerificationClaim.create!(wiki:, article:, article_title: 'Sea_otter', mw_rev_id: 2_998_441,
                              sentence: 'Sea otters use rocks as tools to break open shellfish.',
                              ref_id: 'cite_note-1', cite_text: 'Riedman & Estes 1990',
                              source_url: 'https://example.com/otters')
  end

  before do
    course.campaigns << Campaign.first
    create(:courses_user, course:, user: student, role: CoursesUsers::Roles::STUDENT_ROLE)
    verification_rounds([claim])
    VerificationClaimAssignment.create!(user: student, course:, verification_claim: claim)
    login_as student
    visit "/courses/#{course.slug}/verify_claim"
    choose I18n.t('claim_verification.form.source_access_options.accessed')
    expect(page).to have_content(I18n.t('claim_verification.form.step_verify'), wait: 20)
  end

  def verdict(value)
    I18n.t("claim_verification.form.verdict_options.#{value}")
  end

  # Picks a verdict, puts focus on the verify step's Check answer button (the first
  # form action on the page; the disagreement's comes after it) the way
  # tabbing to it would, and presses Return, returning what Orca said. Orca
  # follows a scripted focus change only after some real input, which the
  # caret move provides.
  def check_with_return(value)
    choose verdict(value)
    move_screen_reader_to('.cv-form__actions button')
    page.execute_script("document.querySelector('.cv-form__actions button').focus()")
    screen_reader_settle
    spoken = press('Return')
    expect(page).to have_css('.cv-feedback', text: "for #{value}", wait: 10)
    spoken + screen_reader_speech_during { sleep 1 }
  end

  def times_said(spoken, text)
    spoken.count { |utterance| utterance.include?(text) }
  end

  it 'reads the feedback on a wrong verdict once, as soon as it appears' do
    spoken = check_with_return('unsupported')
    expect(times_said(spoken, "Feedback on #{claim.id} for unsupported")).to eq(1)
  end

  it 'reads the new feedback when the student checks another verdict' do
    check_with_return('unsupported')
    spoken = check_with_return('contradicted')
    expect(times_said(spoken, "Feedback on #{claim.id} for contradicted")).to eq(1)
    expect(times_said(spoken, "Feedback on #{claim.id} for unsupported")).to eq(0)
  end

  it 'announces completion in place of the old feedback after a disagreement' do
    check_with_return('unsupported')
    fill_in I18n.t('claim_verification.form.disagreement_label'), with: 'The study mentions fish.'
    move_screen_reader_to('.cv-feedback__disagree button')
    page.execute_script("document.querySelector('.cv-feedback__disagree button').focus()")
    screen_reader_settle
    spoken = press('Return')
    expect(page).to have_css('.cv-feedback--complete', wait: 10)
    spoken += screen_reader_speech_during { sleep 1 }
    expect(times_said(spoken, I18n.t('training_status.completed'))).to eq(1)
    expect(times_said(spoken, "Feedback on #{claim.id} for unsupported")).to eq(0)
  end

  it 'reads the feedback on the correct verdict' do
    spoken = check_with_return('full_support')
    expect(times_said(spoken, "Feedback on #{claim.id} for full_support")).to eq(1)
  end
end
