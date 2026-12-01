# frozen_string_literal: true

require 'rails_helper'

describe 'Student users', type: :feature, js: true do
  let(:user) { create(:user, wiki_token: 'foo', wiki_secret: 'bar') }
  let!(:instructor) { create(:user, username: 'Professor Sage') }
  let!(:classmate) { create(:user, username: 'Classmate') }
  let!(:campaign) { create(:campaign) }
  let!(:course) do
    create(:course,
           title: 'An Example Course',
           school: 'University',
           term: 'Term',
           slug: 'University/An_Example_Course_(Term)',
           submitted: true,
           passcode: 'passcode',
           start: '2025-01-01'.to_date,
           end: 1.month.from_now)
  end
  let!(:editathon) do
    create(:editathon,
           title: 'An Example Editathon',
           school: 'University',
           term: 'Term',
           slug: 'University/An_Example_Editathon_(Term)',
           submitted: true,
           passcode: '',
           start: '2025-01-01'.to_date,
           end: 1.month.from_now)
  end

  before do
    ActionController::Base.allow_forgery_protection = true
    page.current_window.resize_to(1920, 1080)
    create(:courses_user,
           user: instructor,
           course:,
           role: CoursesUsers::Roles::INSTRUCTOR_ROLE)
    create(:campaigns_course,
           campaign:,
           course:)
    create(:campaigns_course,
           campaign:,
           course: editathon)
    create(:courses_user,
           user: classmate,
           course:,
           role: CoursesUsers::Roles::STUDENT_ROLE)
  end

  after do
    ActionController::Base.allow_forgery_protection = false
    logout
  end

  describe 'clicking log out' do
    it 'logs them out' do
      login_as(user, scope: :user)

      visit "/courses/#{Course.first.slug}"
      expect(page).to have_content 'Log out'
      expect(page).not_to have_content 'Log in'
      click_link 'Log out'
      expect(page).to have_content 'Log in'
      expect(page).not_to have_content 'Log out'
    end

    it 'does not cause problems if done twice' do
      login_as(user, scope: :user)

      visit "/courses/#{Course.first.slug}"
      click_link 'Log out'
      visit '/sign_out'
    end
  end

  describe 'enrolling and unenrolling by button' do
    before do
      allow(Features).to receive(:wiki_ed?).and_return(false)
    end

    it 'joins and leaves a course' do
      login_as(user, scope: :user)
      stub_oauth_edit
      stub_raw_action
      stub_current_page_content

      # click enroll button, enter passcode in alert popup to enroll
      visit "/courses/#{Course.first.slug}"

      expect(page).to have_content 'An Example Course'

      click_button 'Join course'
      within('.confirm-modal') do
        find('input').set('passcode')
        click_button 'OK'
      end

      sleep 3

      visit "/courses/#{Course.first.slug}/students"
      expect(find('tbody', match: :first)).to have_content User.last.username

      # now unenroll
      visit "/courses/#{Course.first.slug}"

      expect(page).to have_content 'An Example Course'

      click_button 'Leave course'
      within('.confirm-modal') do
        click_button 'OK'
      end

      sleep 3

      visit "/courses/#{Course.first.slug}/students"
      expect(find('tbody', match: :first)).not_to have_content User.last.username
    end

    it 'redirects to an error page if passcode is incorrect, with retry option' do
      login_as(user, scope: :user)
      visit "/courses/#{course.slug}"
      click_button 'Join course'
      within('.confirm-modal') do
        find('input').set('wrong_passcode')
        click_button 'OK'
      end
      expect(page).to have_content 'Incorrect passcode'
      within '.section-header' do
        find('input').set('passcode')
        click_button 'Enroll'
      end
      stub_oauth_edit
      stub_raw_action
      stub_current_page_content
      click_link 'Join'
      expect(page).to have_content 'successfully joined'
      click_link 'Students'
      expect(find('tbody', match: :first)).to have_content user.username
    end

    it 'joins an Editathon without a passcode' do
      login_as(user, scope: :user)
      stub_oauth_edit

      # click enroll button, enter passcode in alert popup to enroll
      visit "/courses/#{editathon.slug}"

      expect(page).to have_content 'An Example Editathon'

      click_button 'Join program'
      within('.confirm-modal') do
        click_button 'OK'
      end

      sleep 3

      visit "/courses/#{editathon.slug}/students"
      expect(find('tbody', match: :first)).to have_content User.last.username
    end
  end

  describe 'visiting the ?enroll=passcode url' do
    # Disable OmniAuth's CSRF protection in tests because Capybara doesn't preserve
    # CSRF tokens through OAuth redirects
    before do
      OmniAuth.config.request_validation_phase = nil
    end

    it 'joins a course' do
      login_as(user, scope: :user)
      stub_oauth_edit
      stub_raw_action
      stub_current_page_content

      visit "/courses/#{Course.first.slug}?enroll=passcode"
      expect(page).to have_content User.last.username
      click_link 'Join'
      expect(page).to have_content 'How to find an article'
      expect(page).to have_content 'Evaluating articles and sources'
      click_link 'Students'
      expect(find('tbody', match: :first)).to have_content User.last.username
      # Now try enrolling again, which shouldn't cause any errors
      visit "/courses/#{Course.first.slug}/enroll/passcode"
    end

    it 'works even if a student is not logged in' do
      login_as(user, scope: :user)
      logout
      OmniAuth.config.test_mode = true
      allow_any_instance_of(OmniAuth::Strategies::Mediawiki)
        .to receive(:callback_url).and_return('/users/auth/mediawiki/callback')
      OmniAuth.config.mock_auth[:mediawiki] = OmniAuth::AuthHash.new(
        provider: 'mediawiki',
        uid: '12345',
        info: { name: 'Ragesock' },
        credentials: { token: 'foo', secret: 'bar' }
      )
      stub_oauth_edit
      stub_raw_action
      stub_current_page_content
      logout
      visit "/courses/#{Course.first.slug}?enroll=passcode"
      find(:link, 'Log in with Wikipedia', match: :first).click
      expect(page).to have_content 'Ragesock'
      # User should be automatically redirected to the enroll link
      # upon login.
      click_link 'Students'
      expect(find('tbody', match: :first)).to have_content 'Ragesock'
    end

    it 'works even if a student has never logged in before' do
      stub_list_users_query_with_no_email # handles the check for wiki email

      OmniAuth.config.test_mode = true
      allow_any_instance_of(OmniAuth::Strategies::Mediawiki)
        .to receive(:callback_url).and_return('/users/auth/mediawiki/callback')
      OmniAuth.config.mock_auth[:mediawiki] = OmniAuth::AuthHash.new(
        provider: 'mediawiki',
        uid: '123456',
        info: { name: 'Ragesoss' },
        credentials: { token: 'foo', secret: 'bar' }
      )
      allow_any_instance_of(WikiApi).to receive(:get_user_id).and_return(234567)
      allow_any_instance_of(WikiApi).to receive(:get_user_info).and_return(nil)
      stub_oauth_edit
      stub_raw_action
      stub_current_page_content
      logout
      visit "/courses/#{Course.first.slug}?enroll=passcode"
      find(:link, 'Log in with Wikipedia', match: :first).click
      expect(find('.intro')).to have_content 'Ragesoss'
      click_link 'Start'
      fill_in 'name', with: 'Sage Ross'
      fill_in 'email', with: 'sage@example.com'
      click_button 'Submit'
      click_link 'Finish'
      # User should be redirected to enroll URL upon completion of
      # onboarding form.
      click_link 'Students'
      expect(find('tbody', match: :first)).to have_content 'Ragesoss'
    end

    it 'does not work if user is not persisted' do
      OmniAuth.config.test_mode = true
      allow_any_instance_of(OmniAuth::Strategies::Mediawiki)
        .to receive(:callback_url).and_return('/users/auth/mediawiki/callback')
      OmniAuth.config.mock_auth[:mediawiki] = OmniAuth::AuthHash.new(
        provider: 'mediawiki',
        uid: '123456',
        info: { name: 'Ragesoss' },
        credentials: { token: 'foo', secret: 'bar' }
      )
      allow(UserImporter).to receive(:from_omniauth).and_return(build(:user, id: 2345678))
      stub_oauth_edit
      logout
      visit "/courses/#{Course.first.slug}/enroll/passcode"
      visit "/courses/#{Course.first.slug}/students"
      sleep 1
      expect(first('tbody')).not_to have_content 'Ragesoss'
    end
  end

  describe 'visiting the dashboard homepage' do
    it 'sees their course' do
      login_as(user, scope: :user)

      create(:courses_user,
             course:,
             user:,
             role: CoursesUsers::Roles::STUDENT_ROLE)

      visit root_path
      expect(page).to have_content 'My Dashboard'
      expect(page).to have_content 'An Example Course'
    end
  end

  describe 'my articles section' do
    it 'lets a student assign an article and update a sandbox' do
      login_as(user, scope: :user)
      # Claiming an available article syncs the talk page and course page.
      stub_oauth_edit
      stub_raw_action
      stub_current_page_content
      create(:courses_user,
             course:,
             user:,
             role: CoursesUsers::Roles::STUDENT_ROLE)
      article = create(:article, title: 'Selfie')
      create(:assignment, course:, article:, article_title: 'Selfie',
                          role: Assignment::Roles::ASSIGNED_ROLE)
      visit "/courses/#{Course.first.slug}/"
      click_button 'Assign myself an article'
      click_button 'Select'
      click_button 'OK'
      click_button 'Done'
      expect(page).to have_text 'Sandbox Draft'
      click_button 'Change sandbox'
      find('input.edit_sandbox_url_input').fill_in with: classmate.username
      click_button 'Submit'
      expect(page).to have_text 'Sandbox url updated successfully.'
    end
  end
end
