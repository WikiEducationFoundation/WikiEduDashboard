# frozen_string_literal: true

require 'rails_helper'

# Opens and closes the Article Viewer from the keyboard, with Orca listening.
# Run with bin/screen-reader-spec; other runs leave it out.
describe 'Article Viewer dialog, used with a screen reader',
         type: :feature, js: true, screen_reader: true do
  let(:course) { create(:course, start: '2017-01-01', end: '2020-01-01') }
  let(:user) { create(:user, username: 'Ragesoss') }
  let(:article) { create(:article, title: 'Nancy_Tuana') }

  before do
    course.campaigns << Campaign.first
    create(:courses_user, course:, user:)
    create(:articles_course, course:, article:, user_ids: [user.id])
    visit "/courses/#{course.slug}/articles"
    focus_opener
  end

  # Orca follows a scripted focus change only after some real input, which the
  # caret move provides.
  def focus_opener
    move_screen_reader_to('button.icon-article-viewer')
    page.execute_script("document.querySelector('button.icon-article-viewer').focus()")
    screen_reader_settle
  end

  it 'announces the article title when opened with Enter' do
    spoken = press('Return')
    expect(page).to have_css('[role=dialog]')
    expect(spoken).to start_with('return')
    expect(spoken.last).to start_with('Nancy Tuana')
  end

  it 'announces the opener button again when closed with Escape' do
    press('Return')
    expect(page).to have_css('[role=dialog]')
    screen_reader_settle
    expect(press('Escape')).to eq(['escape', 'Open Article Viewer', 'button'])
  end
end
