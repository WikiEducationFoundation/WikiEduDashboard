# frozen_string_literal: true

require 'rails_helper'
require "#{Rails.root}/lib/assignment_manager"
require "#{Rails.root}/lib/course_revision_updater"
require "#{Rails.root}/lib/importers/course_upload_importer"

# Wait one second after loading a path
# Allows React to properly load the page
# Remove this after implementing server-side rendering
def js_visit(path, count = 3)
  visit path
  expect(page).to have_content('Help').or have_content('My Dashboard')

# This is a workaround for some of the intermittent errors that occur when
# running capybara with xvfb, which we do on travis-ci and in vagrant.
rescue ActionController::RoutingError => e
  raise e if count < 1
  count -= 1
  js_visit(path, count)
end

user_count = 10
article_count = 19
revision_count = 214
# Dots in course titles will cause errors if routes.rb is misconfigured.
slug = 'This_university.foo/This.course_(term_2015)'
course_start = '2015-01-01'
course_end = '2015-12-31'

describe 'the course page', type: :feature, js: true do
  let(:es_wiktionary) { create(:wiki, language: 'es', project: 'wiktionary') }
  let(:home_wiki) { Wiki.get_or_create language: 'en', project: 'wikipedia' }
  let(:admin) { create(:admin) }
  let(:super_admin) do
    create(:user, username: 'SuperAdmin', permissions: User::Permissions::SUPER_ADMIN)
  end
  let(:update_logs) do
    { 'update_logs' => { 1 => { 'start_time' => 2.hours.ago, 'end_time' => 1.hour.ago } },
      'academic_system' => 'semester' }
  end
  let(:array_revisions) { [] }
  let(:course_id) { 10001 }

  before do
    ActionController::Base.allow_forgery_protection = true
    stub_wiki_validation
    page.current_window.resize_to(1920, 1080)

    course = create(:course,
                    id: course_id,
                    title: 'This.course',
                    slug:,
                    start: course_start.to_date,
                    end: course_end.to_date,
                    timeline_start: course_start.to_date,
                    timeline_end: course_end.to_date,
                    school: 'This university.foo',
                    expected_students: 1,
                    term: 'term 2015',
                    home_wiki_id: home_wiki.id,
                    description: 'This is a great course',
                    flags: update_logs)
    campaign = create(:campaign)
    course.wikis << es_wiktionary
    course.campaigns << campaign

    (1..user_count).each do |i|
      create(:user,
             id: i.to_s,
             username: "Student #{i}",
             trained: i % 2)

      create(:courses_user,
             id: i.to_s,
             course_id:,
             user_id: i.to_s)
    end
    # for testing Activity using Media Wiki API
    user = create(:user, username: 'Sage (Wiki Ed)')
    create(:courses_user, user:, course:)

    ratings = ['fl', 'fa', 'a', 'ga', 'b', 'c', 'start', 'stub', 'list', nil]
    (1...article_count / 2).each do |i|
      create(:article,
             id: i,
             title: "Article #{i}",
             namespace: 0,
             wiki_id:  home_wiki.id,
             rating: ratings[(i + 5) % 10])
    end
    (article_count / 2..article_count).each do |i|
      create(:article,
             id: i,
             title: "Article #{i}",
             namespace: 0,
             wiki_id: es_wiktionary.id) # non-en.wiki articles don't have rating
    end

    # Add some revisions within the course dates
    (1..revision_count).each do |i|
      # Make half of the articles new ones.
      newness = i <= article_count ? i % 2 : 0

      array_revisions << build(:revision_on_memory,
                               user_id: ((i % user_count) + 1).to_s,
                               article_id: ((i % article_count) + 1).to_s,
                               date: '2015-03-01'.to_date,
                               characters: 2,
                               new_article: newness,
                               scoped: true)
    end

    # Add articles not related to the course
    create(:article,
           id: article_count + 1,
           title: 'Before',
           namespace: 0)
    create(:article,
           id: article_count + 2,
           title: 'After',
           namespace: 0)

    week = create(:week,
                  course_id: course.id)
    create(:block,
           kind: Block::KINDS['milestone'],
           week_id: week.id,
           content: 'blocky block')

    ArticlesCourses.update_from_course_revisions(course, array_revisions)
    ArticlesCourses.update_all_caches_from_timeslices(course, course.articles_courses)
    CoursesUsers.update_all_caches_from_timeslices(course.courses_users)
    course.update_cache_from_timeslices

    stub_token_request
  end

  after do
    ActionController::Base.allow_forgery_protection = false
  end

  describe 'overview', type: :smoke do
    it 'displays title, tab links, stats, description, school, term, dates, milestones' do
      js_visit "/courses/#{slug}"

      # Title in the header
      title_text = 'This.course'
      expect(page).to have_content title_text

      # Title in the primary overview section
      title = 'This.course'
      expect(page.find('.primary')).to have_content title

      # Description
      description = 'This is a great course'
      expect(page.find('.primary')).to have_content description

      # School
      school = 'This university'
      expect(page.find('.sidebar')).to have_content school

      # Term
      term = 'term 2015'
      expect(page.find('.sidebar')).to have_content term

      # Course dates
      # These are shown in local browser time. The start time is 00:00 UTC and
      # the end time is 23:59 UTC, so depending the timezone where the tests
      # are run, the day can vary.
      startf = course_start.to_date.strftime('%Y-%m-%d')
      startf_prev = course_start.to_date.prev_day.strftime('%Y-%m-%d')
      endf = course_end.to_date.strftime('%Y-%m-%d')
      endf_next = course_end.to_date.next_day.strftime('%Y-%m-%d')
      expect(page.find('.sidebar')).to have_content(startf).or have_content(startf_prev)
      expect(page.find('.sidebar')).to have_content(endf).or have_content(endf_next)

      # Links
      link = "/courses/#{slug}/home"
      expect(page.has_link?('', href: link)).to be true

      link = "/courses/#{slug}/timeline"
      expect(page.has_link?('', href: link)).to be true

      link = "/courses/#{slug}/activity"
      expect(page.has_link?('', href: link)).to be true

      link = "/courses/#{slug}/students"
      expect(page.has_link?('', href: link)).to be true

      link = "/courses/#{slug}/articles"
      expect(page.has_link?('', href: link)).to be true

      # Milestones
      within '.milestones' do
        expect(page).to have_content 'Milestones'
        expect(page).to have_content 'blocky block'
      end

      expect(page).to be_axe_clean
    end

    it 'get academic_system' do
      academic_system = Course.find_by(slug:).academic_system
      expect(academic_system).to eq('semester')
    end
  end

  describe 'overview details editing' do
    it "doesn't allow null values for passcode" do
      previous_passcode = Course.last.passcode
      login_as(admin)
      js_visit "/courses/#{slug}"
      within '.sidebar' do
        click_button 'Edit Details'
        find('input.passcode').set ''
        accept_alert do
          click_button 'Save'
        end
      end
      expect(Course.last.passcode).to eq(previous_passcode)
    end

    context 'when WikiEd Feature disabled' do
      before { allow(Features).to receive(:wiki_ed?).and_return(false) }

      it 'allow edits for home_wiki' do
        login_as(admin)
        js_visit "/courses/#{slug}"
        within '.sidebar' do
          click_button 'Edit Details'
          within '.home-wiki' do
            find('input').send_keys('es.wiktionary', :enter)
          end
          click_button 'Save'
        end
        expect(page).to have_content 'Edit Details'
        home_wiki_id = Course.find_by(slug:).home_wiki_id
        expect(home_wiki_id).to eq(es_wiktionary.id)
      end
    end
  end

  describe 'articles edited view' do
    it 'displays a list of articles, and sort articles by class' do
      js_visit "/courses/#{slug}/articles"
      expect(page).to have_selector('tr.article', count: article_count)
      rows = page.all('tr.article').count
      expect(rows).to eq(article_count)
      # react-paginate 8.x hardcodes role="navigation" on its <ul>;
      # exclude until library upgrade or local wrapper component.
      expect(page).to be_axe_clean.excluding('.pagination')
    end

    it 'sorts Wikipedia articles by class' do
      js_visit "/courses/#{slug}/articles"
      expect(page).to have_selector('th.sortable', text: 'Class')

      # first click on the Class sorting should sort high to low
      find('th.sortable', text: 'Class').click
      first_rating = page.find(:css, 'table.articles', match: :first).first('td .rating p')
      expect(first_rating).to have_content 'FA'
      # second click should sort from low to high
      find('th.sortable', text: 'Class').click
      new_first_rating = page.find(:css, 'table.articles', match: :first).first('td .rating p')
      expect(new_first_rating).to have_content '-'
      title = page.find(:css, 'table.articles', match: :first).first('td .title')
      expect(title).to have_content 'Article 4'
    end

    it 'does not show ratings for non Wikipedia articles' do
      # Add rating to two es.wiktionary articles
      Article.find(9).update(rating: 'ga')
      Article.find(10).update(rating: 'start')
      articles_with_raiting = Course.find(course_id).articles.where.not(rating: nil).count
      js_visit "/courses/#{slug}/articles"
      expect(page).to have_selector('.rating')
      ratings = page.all('.rating').count
      expect(articles_with_raiting).to be > ratings
    end

    it 'includes a list of available articles' do
      stub_info_query
      course = Course.first
      wiki = Wiki.first
      AssignmentManager.new(user_id: nil,
                            course:,
                            wiki:,
                            title: 'Education',
                            role: 0).create_assignment
      js_visit "/courses/#{slug}/articles"
      expect(page).to have_content 'Available Articles'
      click_link 'Available Articles'

      assigned_articles_section = page.first(:css, '#available-articles')
      expect(assigned_articles_section).to have_content 'Education'
    end

    it 'does not show the "Available Articles" selection when no articles' do
      js_visit "/courses/#{slug}/articles"
      expect(page).not_to have_content 'Available Articles'
    end

    it 'redirects students who try and go to "Available Articles"' do
      js_visit "/courses/#{slug}/articles/available"
      expect(page).to have_current_path("/courses/#{slug}")
    end

    it 'shows an "Add an available article" button for instructors/admins' do
      login_as(admin)
      js_visit "/courses/#{slug}/articles"
      expect(page).to have_content 'Available Articles'
      click_link 'Available Articles'
      assigned_articles_section = page.find(:css, '#available-articles', match: :first)
      expect(assigned_articles_section).to have_content 'Add available articles'
    end

    it 'allow instructor to add an available article' do
      stub_info_query
      login_as(admin)
      stub_oauth_edit
      js_visit "/courses/#{slug}/articles"
      click_link 'Available Articles'
      click_button 'Add available articles'
      page.find(:css, '#available-articles .pop.open', match: :first).first('textarea')
          .set('Education')
      click_button 'Add articles'
      expect(page).to have_selector('#available-articles table.articles')
      assigned_articles_table = page.find(:css, '#available-articles table.articles', match: :first)
      expect(assigned_articles_table).to have_content 'Education'
    end

    it 'allows instructor to remove an available article' do
      stub_info_query
      stub_raw_action
      stub_current_page_content
      Assignment.destroy_all
      login_as(admin)
      stub_oauth_edit
      course = Course.first
      wiki = Wiki.first
      AssignmentManager.new(user_id: nil,
                            course:,
                            wiki:,
                            title: 'Education',
                            role: 0).create_assignment
      js_visit "/courses/#{slug}/articles/available"
      assigned_articles_section = page.find(:css, '#available-articles', match: :first)
      expect(assigned_articles_section).to have_content 'Education'
      expect(Assignment.count).to eq(1)
      expect(assigned_articles_section).to have_content 'Remove'
      click_button 'Remove'
      click_button 'OK'
      expect(assigned_articles_section).not_to have_content 'Education'
    end

    it 'allows student to select an available article' do
      VCR.use_cassette 'assigned_articles_item' do
        stub_info_query
        user = create(:user, id: user_count + 100)
        course = Course.first
        create(:courses_user, course_id: course.id, user_id: user.id,
                              role: CoursesUsers::Roles::STUDENT_ROLE)
        wiki = Wiki.first
        AssignmentManager.new(user_id: nil,
                              course:,
                              wiki:,
                              title: 'Education',
                              role: 0).create_assignment

        login_as(user, scope: :user)
        js_visit "/courses/#{slug}/articles"
        expect(page).to have_content 'Available Articles'
        click_link 'Available Articles'
        assigned_articles_section = page.find(:css, '#available-articles', match: :first)
        expect(assigned_articles_section).to have_content 'Education'
        expect(assigned_articles_section).to have_content 'Select'
        click_button 'Select'
        expect(page).not_to have_content 'Available Articles'
      end
    end
  end

  describe 'students view' do
    before do
      travel_to Date.new(2015, 12, 30)
      course = Course.find(course_id)
      CourseUserWikiTimeslice.create(course_id:, user_id: course.students.first.id,
                                     wiki_id: home_wiki.id, revision_count: 2, start: 2.days.ago,
                                     end: 1.day.ago)
      CourseWikiTimeslice.create(course_id:, wiki_id: home_wiki.id, start: 7.days.ago,
                                 end: 6.days.ago)
      CoursesUsers.update_all_caches_from_timeslices course.courses_users
    end

    after do
      travel_back
    end

    it 'shows a number of most recent revisions for a student' do
      js_visit "/courses/#{slug}/students"
      expect(page).to have_content(User.last.username)
      student_row = 'table.users tbody tr.students:nth-child(2)'
      within(student_row) do
        expect(page).to have_content User.first.username
        within 'td:nth-of-type(4)' do
          expect(page.text).to eq('2')
        end
      end
      expect(page).to be_axe_clean
    end
  end

  describe 'uploads view' do
    before do
      @commons_upload = create(
        :commons_upload,
        user_id: 1,
        file_name: 'File:Example.jpg',
        uploaded_at: '2015-06-01',
        thumburl: 'https://upload.wikimedia.org/wikipedia/commons/a/af/Grottolella.jpg',
        usage_count: 1
      )
    end

    it 'displays a list of uploads' do
      @commons_upload_plural = create(
        :commons_upload,
        user_id: 1,
        file_name: 'File:Example_2.jpg',
        uploaded_at: '2015-06-02',
        thumburl: 'https://upload.wikimedia.org/wikipedia/commons/a/af/Grottolella.jpg',
        usage_count: 2
      )

      js_visit "/courses/#{slug}/uploads"
      expect(page).to have_selector('div.upload', count: 2)

      # Wait for the images and containers to be ready
      expect(page).to have_selector('img[alt$="Example.jpg"]')
      expect(page).to have_selector('img[alt$="Example_2.jpg"]')

      expect(page).not_to have_content I18n.t('courses_generic.uploads_none')
      # Run axe-clean before any hover; hover exposes a pre-existing
      # nested-interactive violation in .upload that should be fixed separately.
      expect(page).to be_axe_clean

      # Hover singular
      # Find the upload container that contains the specific image and hover it
      find('img[alt$="Example.jpg"]').ancestor('.upload').hover
      # Verify correct singular pluralization
      expect(page).to have_css('.usage', text: 'Used in 1 article', wait: 5)

      # Hover plural
      find('img[alt$="Example_2.jpg"]').ancestor('.upload').hover
      # Verify correct plural pluralization
      expect(page).to have_css('.usage', text: 'Used in 2 articles', wait: 5)
    end

    it 'displays view options' do
      js_visit "/courses/#{slug}/uploads"
      expect(page).to have_selector('button#gallery-view')
      expect(page).to have_selector('button#list-view')
      expect(page).to have_selector('button#tile-view')
    end

    it 'displays gallery view by default' do
      js_visit "/courses/#{slug}/uploads"
      expect(page).to have_selector('div.gallery-view')
    end

    it 'displays tile view when tile view is selected' do
      js_visit "/courses/#{slug}/uploads"
      expect(page).to have_selector('button#tile-view')
      find('button#tile-view').click
      expect(page).to have_selector('div.tile-view')
      expect(page).to have_content format_local_datetime(@commons_upload.uploaded_at)
    end

    it 'displays list view and upload viewer when list view is selected' do
      js_visit "/courses/#{slug}/uploads"
      expect(page).to have_selector('div.upload')
      expect(page).to have_selector('button#list-view')
      find('button#list-view').click
      expect(page).to have_selector('div.list-view')
      upload_element = first('tr.upload')
      within(upload_element) do
        first('img').click
      end
      expect(page).to have_selector('div.upload-viewer')
      expect(page).to have_content format_local_date(@commons_upload.uploaded_at)

      # Closes upload viewer
      find('button.icon-close').click
      expect(page).not_to have_selector('div.upload-viewer')
    end

    it 'displays upload viewer when upload is clicked' do
      js_visit "/courses/#{slug}/uploads"
      upload_element = first('div.upload')
      upload_text = upload_element.text
      upload_element.click
      expect(page).to have_selector('div.upload-viewer')
      expect(page).to have_content upload_text
      expect(page).to have_content format_local_date(@commons_upload.uploaded_at)

      # Closes upload viewer
      find('button.icon-close').click
      expect(page).not_to have_selector('div.upload-viewer')
    end
  end

  describe 'activity view' do
    it 'displays a list of edits' do
      Capybara.using_wait_time 10 do
        js_visit "/courses/#{slug}/activity"
        expect(page).to have_css('.revision', minimum: 5)
        expect(page).to be_axe_clean
      end
    end

    it 'shows a translated empty-state message when the course has no alerts' do
      js_visit "/courses/#{slug}/activity/alerts"
      expect(page).to have_content I18n.t('alerts.no_data')
      expect(page).not_to have_content 'missing'
    end
  end

  describe 'resources view' do
    it 'loads cleanly' do
      js_visit "/courses/#{slug}/resources"
      expect(page).to have_content('This.course')
      expect(page).to be_axe_clean
    end
  end

  describe 'uploads view when no uploads' do
    it 'displays a message when there are no uploads in gallery view' do
      js_visit "/courses/#{slug}/uploads"
      expect(page).to have_content 'This project has not contributed any images or other media'
    end

    it 'displays a message when there are no uploads in list view' do
      js_visit "/courses/#{slug}/uploads"
      expect(page).to have_selector('button#list-view')
      find('button#list-view').click
      expect(page).to have_content 'This project has not contributed any images or other media'
    end

    it 'displays a message when there are no uploads in tile view' do
      js_visit "/courses/#{slug}/uploads"
      expect(page).to have_selector('button#tile-view')
      find('button#tile-view').click
      expect(page).to have_content 'This project has not contributed any images or other media'
    end
  end

  describe '/manual_update' do
    it 'updates the course cache' do
      user = create(:user)
      course = Course.find(course_id)
      create(:courses_user,
             course:,
             user:,
             role: 0)
      login_as(super_admin)
      stub_oauth_edit
      # No revisions, so the update runs to the end instead of stopping early.
      stub_request(:any, %r{#{Replica::REPLICA_TOOL_URL}.*})
        .to_return(status: 200, body: '{ "success": true, "data": [] }')

      expect_any_instance_of(CourseRevisionUpdater).to receive(:fetch_revisions_for_course_wiki)
        .at_least(1)
        .and_call_original
      expect(AverageViewsImporter).to receive(:update_outdated_average_views)
      expect_any_instance_of(CourseUploadImporter).to receive(:run)
      js_visit "/courses/#{slug}/manual_update"
      # this is 2 since there's another user(DSMalhotra) for testing the activity view
      updated_user_count = user_count + 2
      expect(page).to have_content "#{updated_user_count}\nStudent Editors"
      expect(page).to have_content 'This Week'
    end

    it 'returns 503 when backup is running' do
      create(:backup, status: 'running')
      login_as(super_admin)
      visit "/courses/#{slug}/manual_update"
      expect(page).to have_content 'not_ready'
    end
  end

  describe 'timeline' do
    it 'does not show authenticated links to a logged out user' do
      js_visit "/courses/#{Course.last.slug}/timeline"

      within '.timeline__week-nav' do
        expect(page).not_to have_content 'Edit Course Dates'
        expect(page).not_to have_content 'Add Week'
      end
    end
  end

  describe 'articles tracking' do
    let(:article) { create(:article) }
    let(:article2) { create(:article, id: 999) }
    let(:user) { create(:user) }
    let(:course) { create(course_type) }

    before do
      create(:articles_course, article:, course:)
      create(:articles_course, article: article2, course:)
      course.students << user
    end

    context 'editathon' do
      let(:course_type) { :editathon }

      it 'does not allow articles to be marked for tracking by students' do
        js_visit "/courses/#{course.slug}/articles"
        expect(page).not_to have_css('.tracking')
      end

      it 'does allows articles to be marked for tracking by instructors/admin' do
        login_as(admin)
        js_visit "/courses/#{course.slug}/articles"
        expect(first('.tracking').find('input').disabled?).to eq(false)
      end

      it 'does not allow articles to be marked for tracking when the course metadata is locked' do
        course.update(flags: { finalized: true })
        login_as(admin)
        js_visit "/courses/#{course.slug}/articles"
        expect(page).to have_content 'History of biology' # article list has loaded
        expect(page).not_to have_css('.tracking')
      end

      it 'marks an article to be excluded once it is untracked' do
        login_as(admin)
        js_visit "/courses/#{course.slug}/articles"
        expect(course.articles_courses.tracked.count).to eq(course.articles_courses.count)
        tracked_before = course.articles_courses.tracked.count
        first('.tracking').click
        # Wait for the async save to complete
        expect(page).to have_css('.tracking')
        sleep 1
        expect(course.articles_courses.tracked.count).to be < tracked_before
      end
    end

    context 'classroom_program_course' do
      let(:course_type) { :course } # Default course is ClassroomProgramCourse

      it 'is not shown for certain course types like ClassroomProgramCourse' do
        login_as(admin)
        js_visit "/courses/#{course.slug}/articles"
        expect(page).not_to have_css('.tracking')
      end
    end
  end
end
