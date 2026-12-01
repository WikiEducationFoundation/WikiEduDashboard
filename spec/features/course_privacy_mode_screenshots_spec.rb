# frozen_string_literal: true

require 'rails_helper'

# `if: ENV['SCREENSHOT']` keeps this out of the default suite — it only defines
# itself when bin/pr-screenshots sets the env var.
describe 'Course privacy mode screenshots', type: :feature, js: true,
                                            if: ENV['SCREENSHOT'] do
  let(:screenshot_dir) { Rails.root.join('tmp/screenshots', ENV['SCREENSHOT']) }

  before do
    FileUtils.mkdir_p(screenshot_dir)
    page.current_window.resize_to(1440, 1000)
    TrainingModule.load_all
    stub_oauth_edit
    user = create(:user, id: 1, permissions: User::Permissions::INSTRUCTOR)
    create(:training_modules_users, user_id: user.id, training_module_id: 3,
                                    completed_at: Time.zone.now)
    login_as(user, scope: :user)
    visit root_path
  end

  after { logout }

  def shoot(name)
    sleep 0.3 # let transitions settle
    page.save_screenshot(screenshot_dir.join("#{name}.png"))
  end

  def fill_in_remaining_course_details
    find('#course_subject').click
    within('#course_subject') { all('div', text: 'Chemistry')[2].click }
    find('#course_expected_students').set('24')
    find('#course_level').click
    within('#course_level') { all('div', text: 'Introductory')[2].click }
    find('#course_format').click
    within('#course_format') { all('div', text: 'In-person')[2].click }
    find('#course_description').set('Students expand Wikipedia articles on topics from the course.')
  end

  it 'captures the privacy-mode checkbox and the resulting course page' do
    visit course_creator_path(privacy_mode: true)
    expect(page).to have_content 'Create a New Course'
    find('#course_title').set('Introduction to Biology')
    find('#course_school').set('State University')
    find('#course_term').set('Fall 2026')
    shoot('01_course_creator_privacy_checkbox')

    find('.course-checkbox__info').hover
    shoot('02_privacy_mode_info_tooltip')

    find('#course_confidential').click
    # Clicking leaves the checkbox focused, which also shows the tooltip.
    # Blur it and move the pointer away so this shot shows the form itself.
    page.execute_script('document.activeElement.blur()')
    find('#course_title').hover
    shoot('03_privacy_mode_selected')

    fill_in_remaining_course_details
    click_button 'Next'
    expect(page).to have_css('.course_start-datetime-control')
    shoot('04_privacy_mode_dates_panel')
  end

  it 'captures a privacy-mode course page as its instructor' do
    course = create(:course, title: obfuscated_title, school: obfuscated_school,
                             term: 'Fall 2026', slug: obfuscated_slug('Fall 2026'),
                             start: 1.month.ago, end: 1.month.from_now)
    create(:confidential_course_detail, course:, real_title: 'Introduction to Biology',
                                        real_school: 'State University')
    create(:courses_user, course:, user: User.find(1),
                          role: CoursesUsers::Roles::INSTRUCTOR_ROLE,
                          real_name: 'Jane Q. Instructor')
    visit "/courses/#{course.slug}"
    expect(page).to have_content obfuscated_title
    shoot('05_privacy_mode_course_page')
  end
end
