# frozen_string_literal: true

require 'rails_helper'
require "#{Rails.root}/lib/wiki_api/article_content"
require "#{Rails.root}/lib/lift_wing_api"

describe 'Assigned Articles view', type: :feature, js: true do
  let(:course) { create(:course) }
  let(:user) { create(:user, username: 'Ragesoss') }
  let(:title) { 'Nancy Tuana' }
  let(:article) { create(:article, title: title.tr(' ', '_')) }

  before do
    login_as(user)
    course.campaigns << Campaign.first
    create(:courses_user, course:, user:)
    stub_revision_feedback(title)
  end

  it 'lets users add and delete feedback about assigned articles' do
    assignment = create(:assignment, article_title: article.title, course:, article:, user:)
    suggestion = 'This is a great article!'
    visit "/courses/#{course.slug}/articles/assigned"
    within('tr', text: title) { click_button 'Feedback' }

    fill_in 'Your suggestions for the editors of the article', with: suggestion
    click_button 'Add Suggestion'
    within('li', text: suggestion) do
      expect(assignment.assignment_suggestions.pluck(:text)).to eq([suggestion])
      click_button 'Delete'
    end

    expect(page).not_to have_content(suggestion)
    expect(assignment.assignment_suggestions.reload).to be_empty
  end
end
