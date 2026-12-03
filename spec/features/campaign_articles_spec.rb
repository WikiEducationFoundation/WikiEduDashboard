# frozen_string_literal: true

require 'rails_helper'

describe 'campaign articles page', type: :feature, js: true do
  let(:slug)  { 'spring_2016' }
  let(:user)  { create(:user) }
  let(:campaign) { create(:campaign) }
  let(:course) { create(:course) }
  let(:article) { create(:article, title: 'ExampleArticle') }
  let!(:articles_course) { create(:articles_course, course:, article:) }
  let!(:campaigns_course) do
    create(:campaigns_course, campaign_id: campaign.id,
                              course_id: course.id)
  end

  it 'shows articles edited by campaign courses' do
    visit "/campaigns/#{campaign.slug}/articles"
    expect(page).to have_content('ExampleArticle')
    expect(page).to be_axe_clean
  end

  it 'shows an explanation when there are too many articles' do
    allow_any_instance_of(CoursesPresenter).to receive(:too_many_articles?).and_return(true)
    visit "/campaigns/#{campaign.slug}/articles"
    expect(page).to have_content('article list for this campaign is too long to be displayed')
  end

  it 'filters articles by title and computed views' do
    other = create(:article, title: '100 dollars')
    create(:articles_course, course:, article: other, first_revision: 10.days.ago,
                             average_views: 100.0, view_count: 0)

    visit "/campaigns/#{campaign.slug}/articles?view_count_from=500"
    expect(page).to have_content('100 dollars')
    expect(page).not_to have_content('ExampleArticle')

    visit "/campaigns/#{campaign.slug}/articles?title=100%25"
    expect(page).not_to have_content('100 dollars')
  end

  it 'sorts server-side when selecting from the sort dropdown' do
    visit "/campaigns/#{campaign.slug}/articles"
    find('select.sorts').select('Title')
    expect(page).to have_current_path(/sort=title&direction=asc/)
  end

  it 'lists deleted articles after live articles by default' do
    deleted = create(:article, title: 'DeletedBigArticle', deleted: true)
    create(:articles_course, course:, article: deleted, character_sum: 9999)
    articles_course.update!(character_sum: 10)

    visit "/campaigns/#{campaign.slug}/articles"
    titles = all('tbody.list td.title').map(&:text)
    expect(titles.first).to include('ExampleArticle')
    expect(titles.last).to include('DeletedBigArticle')
  end

  it 'sorts server-side when clicking Wiki and Course headers' do
    visit "/campaigns/#{campaign.slug}/articles"
    find('th[data-backend-column="lang_project"]').click
    expect(page).to have_current_path(/sort=lang_project&direction=asc/)

    find('th[data-backend-column="course_title"]').click
    expect(page).to have_current_path(/sort=course_title&direction=asc/)
  end
end
