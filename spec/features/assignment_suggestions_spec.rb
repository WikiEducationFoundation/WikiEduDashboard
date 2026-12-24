# frozen_string_literal: true

require 'rails_helper'
require "#{Rails.root}/lib/wiki_edits"
require "#{Rails.root}/lib/wiki_api/article_content"

describe 'Instructor suggestions', type: :feature, js: true do
  let(:course) { create(:course) }
  let(:student) { create(:user, username: 'Alice') }
  let(:instructor) { create(:instructor) }
  let(:article) { create(:article, title: 'Sea_otter') }
  let!(:assignment) do
    create(:assignment, course:, user: student, article:, article_title: article.title,
                        role: Assignment::Roles::ASSIGNED_ROLE)
  end
  let(:path) { "/courses/#{course.slug}/articles/assigned" }

  before do
    course.campaigns << Campaign.first
    create(:courses_user, course:, user: student)
    create(:courses_user, course:, user: instructor, role: CoursesUsers::Roles::INSTRUCTOR_ROLE)
    allow_any_instance_of(WikiEdits).to receive(:oauth_credentials_valid?).and_return(true)
    allow_any_instance_of(WikiApi::ArticleContent).to receive(:latest_revision_id).and_return(nil)
  end

  it 'lets the student address a suggestion and shows its status to the instructor' do
    login_as(instructor)
    visit path
    click_button 'Feedback'
    find('textarea.feedback-form').fill_in with: 'Check the population data'
    click_button 'Add Suggestion'
    expect(page).to have_css('li', text: 'Check the population data Pending')
    expect(page).not_to have_button('Mark as addressed')

    login_as(student)
    visit path
    click_button 'Feedback'
    click_button 'Mark as addressed'
    expect(page).to have_css('li', text: 'Check the population data Addressed')

    login_as(instructor)
    visit path
    click_button 'Feedback'
    expect(page).to have_css('li', text: 'Check the population data Addressed')
    expect(page).not_to have_button('Mark as addressed')
    within('li', text: 'Check the population data') { click_button 'Delete' }
    expect(page).not_to have_text('Check the population data')
  end

  it 'keeps feedback and progress separate for two students editing the same article' do
    bob = create(:user, username: 'Bob')
    create(:courses_user, course:, user: bob)
    create(:assignment, course:, user: bob, article:, article_title: article.title,
                        role: Assignment::Roles::ASSIGNED_ROLE)
    create(:assignment_suggestion, assignment:, user: instructor, text: 'Check the dates')

    login_as(instructor)
    visit path
    click_button 'Feedback (Bob)'
    expect(page).to have_css('h2', text: 'Feedback (Bob)')
    find('textarea.feedback-form').fill_in with: 'Cite a source'
    click_button 'Add Suggestion'
    expect(page).to have_css('li', text: 'Cite a source Pending')

    login_as(student)
    visit path
    click_button 'Feedback (Bob)'
    expect(page).to have_css('li', exact_text: 'Cite a source')
    expect(page).not_to have_button('Mark as addressed')

    login_as(bob)
    visit path
    click_button 'Feedback (Bob)'
    within('li', text: 'Cite a source') { click_button 'Mark as addressed' }
    expect(page).to have_css('li', text: 'Cite a source Addressed')

    login_as(instructor)
    visit path
    click_button 'Feedback (Bob)'
    expect(page).to have_css('li', text: 'Cite a source Addressed')
    click_button 'Close'
    click_button 'Feedback (Alice)'
    expect(page).to have_css('li', text: 'Check the dates Pending')
    expect(page).not_to have_text('Cite a source')
  end

  it 'tracks suggestions for the editor when the article also has a reviewer' do
    peer = create(:user, username: 'Classmate')
    create(:courses_user, user: peer, course:)
    create(:assignment, course:, user: peer, article:, article_title: article.title,
                        role: Assignment::Roles::REVIEWING_ROLE)
    create(:assignment_suggestion, assignment:, user: peer, text: 'Check the spelling')
    create(:assignment_suggestion, assignment:, user: instructor, text: 'Cite a source')
    create(:assignment_suggestion, assignment:, user: instructor, text: 'Update the map')

    login_as(student)
    visit path
    click_button 'Feedback'
    expect(page).to have_button('Mark as addressed', count: 2)
    within('li', text: 'Cite a source') { click_button 'Mark as addressed' }
    expect(page).to have_css('li', text: 'Cite a source Addressed')

    login_as(instructor)
    visit path
    click_button 'Feedback'
    expect(page).to have_css('li', text: 'Cite a source Addressed')
    expect(page).to have_css('li', text: 'Update the map Pending')
    expect(page).to have_css('li', exact_text: 'Check the spelling')
  end
end
