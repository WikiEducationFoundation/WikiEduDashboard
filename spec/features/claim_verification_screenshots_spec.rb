# frozen_string_literal: true

require 'rails_helper'

# Screenshot harness for the fact-verification exercise, used to build
# before/after images for PR descriptions. Gated on ENV['SCREENSHOT'] so it
# contributes nothing to the regular suite:
#
#   SCREENSHOT=after bundle exec rspec spec/features/claim_verification_screenshots_spec.rb
#
# Output lands in tmp/screenshots/$SCREENSHOT/, which is where bin/pr-screenshots
# and bin/open-pr look for the images referenced by tmp/pr_description.md.
#
# The rounds are the real ones from config/claim_verification_rounds.yml: its
# nine claims are seeded here from the article and sentence in the comment
# above each, and its feedback is pointed at the seeded rows, so the pages
# show the claims and feedback students will see. The citations are not in
# that file, so each claim's cited source is a bracketed stand-in. Nothing
# here fetches from the network.
describe 'Fact verification exercise screenshots', type: :feature, js: true,
         if: ENV['SCREENSHOT'] do
  let(:screenshot_dir) { Rails.root.join('tmp', 'screenshots', ENV.fetch('SCREENSHOT')) }
  let(:wiki) { Wiki.get_or_create(language: 'en', project: 'wikipedia') }
  let(:course) do
    create(:course, title: 'Marine Ecology',
                    school: 'Coastal State University',
                    term: 'Spring 2027',
                    slug: 'Coastal_State_University/Marine_Ecology_(Spring_2027)',
                    subject: 'Ecology',
                    home_wiki: wiki,
                    start: 1.month.ago,
                    end: 3.months.from_now)
  end
  let(:student) { create(:user, username: 'Jordan Reyes', onboarded: true) }
  let(:rounds_file) { Rails.root.join('config', 'claim_verification_rounds.yml') }

  # Production claim id => the seeded VerificationClaim standing in for it.
  let(:claims) do
    File.read(rounds_file)
        .scan(/^\s*# (.+?): “(.+)”\n\s*- id: (\d+)$/)
        .each_with_index.to_h do |(title, sentence, id), index|
      [id.to_i, seed_claim(title.tr(' ', '_'), sentence, id, index)]
    end
  end

  def seed_claim(title, sentence, production_id, index)
    article = create(:article, wiki:, title:, mw_page_id: 90_000 + index,
                               namespace: Article::Namespaces::MAINSPACE)
    VerificationClaim.create!(wiki:, article:, article_title: title,
                              mw_rev_id: 1_290_000_000 + index, sentence:,
                              ref_id: 'cite_note-1',
                              cite_text: "[citation of the source for claim #{production_id}]",
                              source_url: 'https://example.org/source')
  end

  # The real rounds, with each claim id swapped for its seeded row's.
  def use_real_rounds
    definition = YAML.load_file(rounds_file)
    definition['rounds'].each do |round|
      round['claims'].each { |claim| claim['id'] = claims.fetch(claim['id']).id }
    end
    allow(ClaimVerification::Rounds).to receive(:definition).and_return(definition)
  end

  before do
    use_real_rounds
    course.campaigns << Campaign.first
    create(:courses_user, course:, user: student, role: CoursesUsers::Roles::STUDENT_ROLE)
    FileUtils.mkdir_p(screenshot_dir)
    page.current_window.resize_to(1440, 1100)
  end

  after { logout }

  # Clip a screenshot to one element, found by a JavaScript expression. Pages
  # here are taller than the viewport (and headless Chrome caps window
  # height), so emulate a viewport tall enough for the whole document to lay
  # out with no scrolling, clip to the element's box in document coordinates,
  # then clear the override so later steps still work. The scrollbar is
  # hidden throughout: the capture renders without one, and a centred column
  # measured with it would sit 7.5px further right in the image, losing its
  # right edge.
  def shoot_element(js_element, name)
    sleep 0.4
    cdp = page.driver.browser
    page.execute_script("document.documentElement.style.overflow = 'hidden'")
    height = page.evaluate_script('document.documentElement.scrollHeight').to_i
    cdp.execute_cdp('Emulation.setDeviceMetricsOverride',
                    width: 1440, height: height + 240, deviceScaleFactor: 1, mobile: false)
    sleep 0.6
    rect = page.evaluate_script(<<~JS)
      (function () {
        // Round outwards on both sides: a box that starts on a half pixel
        // would otherwise lose its right border.
        var r = (#{js_element}).getBoundingClientRect();
        var left = Math.floor(r.left + window.scrollX);
        var top = Math.floor(r.top + window.scrollY);
        return { x: left, y: top, width: Math.ceil(r.right + window.scrollX) - left,
                 height: Math.ceil(r.bottom + window.scrollY) - top + 4 };
      })()
    JS
    shot = cdp.execute_cdp('Page.captureScreenshot', format: 'png', captureBeyondViewport: true,
                                                     clip: { x: rect['x'], y: rect['y'],
                                                             width: rect['width'],
                                                             height: rect['height'], scale: 1 })
    File.binwrite(screenshot_dir.join("#{name}.png"), Base64.decode64(shot['data']))
    cdp.execute_cdp('Emulation.clearDeviceMetricsOverride')
    page.execute_script("document.documentElement.style.overflow = ''")
    sleep 0.3
  end

  def exercise
    "document.querySelector('.claim-verification-exercise')"
  end

  # The verify step: the last step card of the taken claim's form.
  def verify_step
    "Array.from(document.querySelectorAll('.cv-form__step')).pop()"
  end

  def verdict(value)
    I18n.t("claim_verification.form.verdict_options.#{value}")
  end

  def take_claim(production_id)
    within('.claim-verification-exercise__choice', text: claims[production_id].sentence) do
      click_button I18n.t('claim_verification.select_claim')
    end
    expect(page).to have_content(I18n.t('claim_verification.your_selected_claim'), wait: 10)
  end

  def check_verdict(value)
    choose verdict(value)
    click_button I18n.t('claim_verification.form.submit')
    expect(page).to have_css('.cv-feedback', wait: 10)
  end

  def next_round
    click_button I18n.t('application.next')
    expect(page).to have_css('.claim-verification-exercise__choice', wait: 10)
  end

  it 'captures a student working through the three rounds' do
    login_as(student, scope: :user)
    visit "/courses/#{course.slug}/verify_claim"
    expect(page).to have_css('.claim-verification-exercise__choice', count: 3, wait: 20)
    shoot_element(exercise, '01_round_1_picker')

    take_claim(578)
    shoot_element(exercise, '02_taken_claim')

    # Saying they couldn't get the source brings up the prompt to choose
    # another claim instead.
    choose I18n.t('claim_verification.form.source_access_options.nonexistent')
    expect(page).to have_css('.cv-form__prompt')
    shoot_element("document.querySelector('.cv-form__step')", '03_no_source')

    choose I18n.t('claim_verification.form.source_access_options.accessed')
    expect(page).to have_content(I18n.t('claim_verification.form.step_verify'))
    shoot_element(exercise, '04_verify_step')

    check_verdict('partial_support')
    shoot_element(verify_step, '05_wrong_verdict')

    check_verdict('undetermined')
    shoot_element(verify_step, '06_undetermined')

    check_verdict('full_support')
    expect(page).to have_css('.cv-feedback--correct')
    shoot_element(exercise, '07_round_done')

    next_round
    shoot_element(exercise, '08_round_2_picker')

    take_claim(1062)
    choose I18n.t('claim_verification.form.source_access_options.accessed')
    check_verdict('full_support')
    fill_in I18n.t('claim_verification.form.disagreement_label'),
            with: 'The source calls India a hub for clients from many countries.'
    within('.cv-feedback__disagree') { click_button I18n.t('claim_verification.form.submit') }
    expect(page).to have_button(I18n.t('application.next'), wait: 10)
    shoot_element(verify_step, '09_disagreed')

    next_round
    take_claim(791)
    choose I18n.t('claim_verification.form.source_access_options.accessed')
    check_verdict('unsupported')
    click_button I18n.t('application.next')
    all_verified = I18n.t('claim_verification.claims_verified', verified: 3, total: 3)
    expect(page).to have_content(all_verified, wait: 10)
    shoot_element(exercise, '10_complete')

    fill_in I18n.t('claim_verification.form.other_comments_label'),
            with: 'Checking the partial claim took the longest.'
    click_button I18n.t('claim_verification.form.submit')
    expect(page).to have_button(I18n.t('claim_verification.form.edit_response'), wait: 10)
    shoot_element("Array.from(document.querySelectorAll('.cv-form__step')).pop()",
                  '11_comments_saved')
  end

  # A student who finished: round 1 correct on the second try, round 2 kept
  # a wrong verdict and disagreed, round 3 correct first time; plus comments.
  def seed_finished_student
    finished = [[578, 'supported', %w[partial_support full_support], nil],
                [1062, 'partial', %w[full_support],
                 'The source calls India a hub for clients from many countries.'],
                [791, 'unsupported', %w[unsupported], nil]]
    finished.each { |args| seed_response(*args) }
    VerificationClaimAssignment.create!(user: student, course:, verification_claim: claims[791],
                                        comments: 'Checking the partial claim took the longest.',
                                        completed_at: Time.zone.now)
  end

  def seed_response(production_id, round, verdicts, disagreement)
    response = VerificationClaimResponse.new(
      user: student, course:, verification_claim: claims[production_id], round:,
      answers: { 'source_access' => 'accessed', 'verdict' => verdicts.last,
                 'disagreement' => disagreement }.compact,
      completed_at: Time.zone.now
    )
    verdicts.each { |value| response.record_attempt(value) }
    response.save!
  end

  def instructor
    @instructor ||= create(:user, username: 'Prof. Avery', onboarded: true).tap do |user|
      create(:courses_user, course:, user:, role: CoursesUsers::Roles::INSTRUCTOR_ROLE)
    end
  end

  it 'captures the submissions page an instructor reads' do
    seed_finished_student
    stub_token_request
    login_as(instructor, scope: :user)

    visit "/courses/#{course.slug}/verify_claim/responses"
    expect(page).to have_css('.cv-round-outcome', count: 3, wait: 20)
    shoot_element("document.querySelector('.claim-verification-responses')",
                  '12_instructor_responses')
  end

  it 'captures the Assignments tab grader and the students-tab popover' do
    TrainingModule.load_all
    exercise_module = TrainingModule.find_by(slug: 'fact-verification-exercise')
    create(:block, week: create(:week, course:), due_date: course.start + 1.week,
                   training_module_ids: [exercise_module.id])
    seed_finished_student
    tmu = TrainingModulesUsers.create!(user: student, training_module_id: exercise_module.id,
                                       completed_at: Time.zone.now)
    tmu.mark_completion(true, course.id)
    tmu.save!
    stub_token_request
    login_as(instructor, scope: :user)

    visit "/courses/#{course.slug}/verify_claim/responses"
    expect(page).to have_css('.assignments-tab__student .cv-round-outcome', count: 3, wait: 20)
    shoot_element("document.querySelector('.assignments-tab__student')", '13_grader')

    visit "/courses/#{course.slug}/students/articles/#{ERB::Util.url_encode(student.username)}"
    find('tr.students-exercise', wait: 20).click
    click_button I18n.t('claim_verification.form.submitted_heading'), wait: 10
    expect(page).to have_css('.cv-response-pop .cv-round-outcome', count: 3, wait: 10)
    # The popover scrolls; let it grow so the shot shows everything in it.
    page.execute_script(<<~JS)
      document.querySelectorAll('.cv-response-pop .pop, .cv-response-pop .pop *').forEach(
        function (el) { el.style.maxHeight = 'none'; el.style.overflow = 'visible'; }
      );
    JS
    shoot_element("document.querySelector('.cv-response-pop .pop')", '14_students_tab_popover')
  end
end
