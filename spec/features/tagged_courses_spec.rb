# frozen_string_literal: true

require 'rails_helper'

describe 'tagged courses pages', type: :feature, js: true do
  let(:admin) { create(:admin) }
  let(:course) { create(:course) }
  let(:article) { create(:article, title: 'TestArticle') }

  before do
    allow_any_instance_of(ApplicationController).to receive(:current_user).and_return(admin)
    create(:tag, course:, tag: 'test_tag')
    create(:articles_course, article:, course:)
    create(:alert, course:, type: 'BadWorkAlert')
  end

  it 'finds a tag from the admin index and opens its courses' do
    create(:tag, course:, tag: 'unrelated_tag', key: 'unrelated')
    visit '/admin'
    click_link 'Course tags'
    expect(page).to have_link('unrelated_tag')
    expect(page).to be_axe_clean
    fill_in 'Search tags', with: 'test'
    click_button 'Search'
    expect(page).not_to have_link('unrelated_tag')
    click_link 'test_tag'
    expect(page).to have_content(course.title)
    click_link 'Course tags'
    expect(page).to have_link('unrelated_tag')
  end

  it 'sorts matching tags by name, numeric count and latest course date' do
    10.times do |i|
      other = create(:course, slug: "test/course_#{i}", start: '2014-12-01')
      create(:tag, course: other, tag: 'z_test', key: 'z')
      create(:tag, course: other, tag: 'a_test', key: 'a') if i < 2
    end
    create(:tag, course:, tag: 'unrelated', key: 'other')
    visit '/tagged_courses?q=test'

    within('#course-tags') do
      expect(page).to have_css('th[aria-sort="descending"]', text: 'Courses')
      expect(tag_names).to eq(%w[z_test a_test test_tag])
      click_button 'Courses'
      expect(tag_names).to eq(%w[test_tag a_test z_test])
      find_button('Tag').send_keys(:enter)
      expect(tag_names).to eq(%w[a_test test_tag z_test])
      expect(page).to have_css('th[aria-sort]', count: 1)
      expect(page).to have_css('th[aria-sort="ascending"]', text: 'Tag')
      click_button 'Latest start'
      expect(tag_names.first).to eq('test_tag')
      click_button 'Latest start'
      expect(tag_names.last).to eq('test_tag')
    end
  end

  def tag_names
    all('tbody a').map(&:text)
  end

  it 'show list of courses with the tag' do
    visit '/tagged_courses/test_tag/programs'
    expect(page).to have_content(course.title)
    expect(page).to be_axe_clean
  end

  it 'show list of articles for courses with the tag' do
    visit '/tagged_courses/test_tag/articles'
    expect(page).to have_content(article.title)
    expect(page).to have_link('Course tags', href: tagged_courses_path)
    expect(page).to be_axe_clean.excluding('.pagination')
  end

  it 'show list of alerts for courses with the tag' do
    visit '/tagged_courses/test_tag/alerts'
    expect(page).to have_content('BadWorkAlert')
    expect(page).to have_link('Course tags', href: tagged_courses_path)
    expect(page).to be_axe_clean
  end
end
