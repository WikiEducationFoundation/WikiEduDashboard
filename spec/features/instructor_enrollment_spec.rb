# frozen_string_literal: true

require 'rails_helper'

describe 'Instructor enrollment in Edit Details', type: :feature, js: true do
  let(:course) { create(:basic_course, flags:) }
  let(:instructor) { create(:user, username: 'CourseInstructor') }
  let(:editor) { create(:user) }

  before do
    allow(Features).to receive(:wiki_ed?).and_return(false)
    stub_token_request
    course.campaigns << Campaign.first
    create(:courses_user, course:, user: instructor, role: CoursesUsers::Roles::INSTRUCTOR_ROLE)
  end

  def edit_details_as(user)
    login_as user
    visit "/courses/#{course.slug}"
    click_button 'Edit Details'
    expect(page).to have_button 'Save'
  end

  def instructor_row
    find('.course-details .module__data > div', text: instructor.username)
  end

  shared_examples 'restricted instructor enrollment' do
    it 'hides instructor enrollment from non-admin staff in Edit Details' do
      create(:courses_user, course:, user: editor, role: CoursesUsers::Roles::WIKI_ED_STAFF_ROLE)
      edit_details_as(editor)
      expect(instructor_row).not_to have_button('Enroll Button', disabled: :all)
    end

    it 'hides instructor enrollment from campaign organizers in Edit Details' do
      create(:campaigns_user, campaign: course.campaigns.first, user: editor,
                              role: CampaignsUsers::Roles::ORGANIZER_ROLE)
      edit_details_as(editor)
      expect(instructor_row).not_to have_button('Enroll Button', disabled: :all)
    end
  end

  context 'with locked metadata' do
    let(:flags) { { purgeable: true } }

    include_examples 'restricted instructor enrollment'

    it 'shows instructor enrollment to admins who are not course instructors' do
      edit_details_as(create(:admin))
      expect(instructor_row).to have_button 'Enroll Button'
    end
  end

  context 'with unlocked metadata' do
    let(:flags) { {} }

    include_examples 'restricted instructor enrollment'
  end
end
