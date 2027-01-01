# frozen_string_literal: true

require 'rails_helper'

describe 'Article Viewer', type: :feature, js: true do
  # Include Ragesoss's 2016 edit to Nancy Tuana in the requested authorship period.
  let(:course) { create(:course, start: '2016-01-01', end: '2020-01-01') }
  let(:user) { create(:user, username: 'Ragesoss') }
  let(:article) { create(:article, title: 'Nancy_Tuana') }
  let(:instructor) { create(:user, username: 'Instructor') }

  before do
    course.campaigns << Campaign.first
    create(:courses_user, course:, user:)
    create(:courses_user, course:, user: instructor,
                          role: CoursesUsers::Roles::INSTRUCTOR_ROLE)
    create(:articles_course, course:, article:, user_ids: [user.id])
  end

    it 'closes with Escape and removes the showArticle param' do
    login_as user
    visit "/courses/#{course.slug}/articles"
    find('button.icon-article-viewer').click

    expect(page).to have_css('.article-viewer')
    expect(page.current_url).to include("showArticle=#{article.id}")

    find('body').send_keys(:escape)
    expect(page).to have_no_css('.article-viewer')
    expect(page).to have_no_current_path(/showArticle=/, url: true)
  end

  it 'ignores Escape while typing in the bad-work alert' do
    stub_token_request
    login_as instructor
    visit "/courses/#{course.slug}/articles"
    find('button.icon-article-viewer').click
    find('button', text: 'Quality Problems?').click

    find_field('submit-bad-work-alert').send_keys('draft text', :escape)
    expect(page).to have_css('.article-viewer')
    expect(page).to have_field('submit-bad-work-alert', with: 'draft text')

    # With focus outside the field, the same key closes the viewer. This also
    # shows the handler is alive, so the check above isn't passing trivially.
    page.execute_script('document.activeElement.blur()')
    find('body').send_keys(:escape)
    expect(page).to have_no_css('.article-viewer')
  end


  it 'closes with Escape when opened from a showArticle permalink' do
    login_as user
    visit "/courses/#{course.slug}/articles?showArticle=#{article.id}"

    expect(page).to have_css('.article-viewer', wait: 10)
    find('body').send_keys(:escape)

    expect(page).to have_no_css('.article-viewer')
    expect(page).to have_no_current_path(/showArticle=/, url: true)
  end

  it 'shows list of students who edited the article' do
    pending 'This fails on CI because of a CORS error, possible related to an outdated polyfill'

    visit "/courses/#{course.slug}/articles"
    find('button.icon-article-viewer').click
    expect(page).to have_content("Edits by: \nRagesoss", wait: 10)
    # once authorship date loads
    within(:css, '.article-viewer-legend.user-legend-name.user-highlight-1', wait: 20) do
      # click to scroll to next highlight
      find('img.user-legend-hover').click
    end

    pass_pending_spec
  end

  describe 'navigating authorship highlights' do
    # Serve both Wikipedia and WhoColor responses in Chrome so these checks
    # run even when the live service example above is pending.
    def open_with_highlights(html)
      visit "/courses/#{course.slug}/articles"
      page.execute_script(<<~JS, html)
        const html = arguments[0];
        const realFetch = window.fetch;
        const respond = data => Promise.resolve(Response.json(data));
        window.fetch = (url, options) => {
          const { pathname, searchParams } = new URL(url, location.href);
          if (pathname.startsWith('/en/whocolor/')) {
            return respond({ success: true, extended_html: html,
              tokens: [[0, 'philosopher', 1, [], [], '319203', 0]] });
          }
          if (pathname !== '/w/api.php') return realFetch(url, options);
          if (searchParams.get('action') === 'parse') {
            return respond({ parse: { pageid: 1, text: { '*': '<p>Nancy Tuana</p>' } } });
          }
          if (searchParams.get('list') === 'users') {
            return respond({ query: { users: [{ userid: 319203, name: 'Ragesoss' }] } });
          }
          const revision = { revid: 1, timestamp: '2016-10-01T00:00:00Z' };
          return respond({ query: { pages: { 1: { pageid: 1, revisions: [revision] } } } });
        };
      JS
      find('button.icon-article-viewer').click
    end

    it 'moves focus to a highlighted infobox edit' do
      open_with_highlights(<<~HTML)
        <p>Nancy Tuana</p>
        <table class="infobox"><tr><td>
          <span class="editor-token token-editor-319203" id="token-0">Philosopher</span>
        </td></tr></table>
      HTML
      find('button.article-viewer-legend-button').click
      expect(page).to have_css('.infobox .authorship-run:focus', text: 'Philosopher')
    end

    it 'explains a hidden contribution without offering to scroll to it' do
      open_with_highlights(<<~HTML)
        <div class="shortdescription" style="display:none">
          <span class="editor-token token-editor-319203" id="token-0">Philosopher</span>
        </div>
        <p>Nancy Tuana</p>
      HTML
      find('.article-viewer-legend', text: user.username).hover
      message = I18n.t('users.contributions_not_highlighted', username: user.username)
      expect(page).to have_text(message)
      expect(page).to have_no_css('button.article-viewer-legend-button')
    end
  end

  it 'lets an instructor report bad work' do
    pending 'This fails on CI because of a CORS error, possible related to an outdated polyfill'

    stub_token_request
    login_as(instructor)
    visit "/courses/#{course.slug}/articles"
    find('button.icon-article-viewer').click
    expect(page).to have_content("Edits by: \nRagesoss", wait: 10)
    find('button', text: 'Quality Problems?').click
    fill_in 'submit-bad-work-alert', with: 'Something has gone terribly wrong'
    click_button 'Notify Wiki Expert'
    expect(page).to have_content('Thank you! Contact your Wiki Expert')

    pass_pending_spec
  end
    it 'exposes the viewer as a labelled modal dialog' do
    login_as user
    visit "/courses/#{course.slug}/articles"
    find('button.icon-article-viewer').click

    dialog = find('.article-viewer[role="dialog"]')
    expect(dialog['aria-modal']).to eq('true')

    title_id = dialog['aria-labelledby']
    expect(title_id).to be_present
    expect(page).to have_css("[id=\"#{title_id}\"].article-viewer-title")

    expect(page).to have_css('.article-viewer:focus, .article-viewer :focus')
  end
    it 'returns focus to the opener when closed with Escape' do
    login_as user
    visit "/courses/#{course.slug}/articles"
    find('button.icon-article-viewer').click
    expect(page).to have_css('.article-viewer')

    find('body').send_keys(:escape)
    expect(page).to have_no_css('.article-viewer')
    expect(page).to have_css('button.icon-article-viewer:focus')
  end
end
