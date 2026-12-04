# frozen_string_literal: true

require 'rails_helper'

describe 'campaign users search and pagination', type: :feature, js: true do
  let(:campaign) { create(:campaign) }
  let!(:course1) do
    create(:course, title: 'Biology 101', slug: 'State_University/Biology_101_(Fall_2024)')
  end
  let!(:course2) do
    create(:course, title: 'History of Art', slug: 'Arts_College/History_of_Art_(Fall_2024)')
  end
  let!(:course3) do
    create(:course, title: 'Physics 301', slug: 'Tech_Institute/Physics_301_(Fall_2024)')
  end

  let!(:user1) { create(:user, username: 'AliceEditor') }
  let!(:user2) { create(:user, username: 'BobWriter') }
  let!(:user3) { create(:user, username: 'CharlieWiki') }

  before do
    create(:campaigns_course, campaign:, course: course1)
    create(:campaigns_course, campaign:, course: course2)
    create(:campaigns_course, campaign:, course: course3)

    create(:courses_user, course: course1, user: user1,
                          role: CoursesUsers::Roles::STUDENT_ROLE, revision_count: 50)
    create(:courses_user, course: course2, user: user2,
                          role: CoursesUsers::Roles::STUDENT_ROLE, revision_count: 25)
    create(:courses_user, course: course3, user: user3,
                          role: CoursesUsers::Roles::STUDENT_ROLE, revision_count: 5)
  end

  describe 'search form and advanced filters' do
    before do
      visit "/campaigns/#{campaign.slug}/users"
    end

    it 'searches by username' do
      fill_in 'username_query', with: 'Alice'
      click_button I18n.t('campaign.search')

      expect(page).to have_content('AliceEditor')
      expect(page).not_to have_content('BobWriter')
      expect(page).not_to have_content('CharlieWiki')
    end

    it 'hides advanced search by default and toggles on click' do
      expect(page).to have_selector('#advanced_search_fields.hidden', visible: :all)
      click_button 'toggle_advanced_search'
      expect(page).not_to have_selector('#advanced_search_fields.hidden', visible: :all)
    end

    it 'filters by edit count from and to' do
      click_button 'toggle_advanced_search'
      fill_in 'edit_count_min', with: '10'
      fill_in 'edit_count_max', with: '30'
      click_button I18n.t('campaign.search')

      expect(page).to have_content('BobWriter')
      expect(page).not_to have_content('AliceEditor')
      expect(page).not_to have_content('CharlieWiki')
    end

    it 'filters by multiple selected programs' do
      click_button 'toggle_advanced_search'
      find('.program-select-wrapper .ts-control').click
      find('.ts-dropdown .option', text: 'Biology 101').click
      find('.ts-dropdown .option', text: 'History of Art').click
      click_button I18n.t('campaign.search')

      expect(page).to have_content('AliceEditor')
      expect(page).to have_content('BobWriter')
      expect(page).not_to have_content('CharlieWiki')
    end

    it 'clears all filters' do
      fill_in 'username_query', with: 'Alice'
      click_button I18n.t('campaign.search')
      expect(page).not_to have_content('BobWriter')

      click_button 'clear_filters'
      expect(page).to have_content('AliceEditor')
      expect(page).to have_content('BobWriter')
      expect(page).to have_content('CharlieWiki')
    end
  end

  describe 'backend pagination and sorting' do
    it 'displays 25 users per page and navigates to page 2' do
      25.times do |i|
        u = create(:user, username: "PagedEditor#{format('%02d', i)}")
        create(:courses_user, course: course1, user: u,
                              role: CoursesUsers::Roles::STUDENT_ROLE, revision_count: 1)
      end

      visit "/campaigns/#{campaign.slug}/users"
      expect(page).to have_css('#users_table tbody tr', count: 25)
      expect(page).to have_content('Page 1 of 2 (25 out of 28)')

      within('.pagination-container') do
        click_link '2'
      end
      expect(page).to have_css('#users_table tbody tr', count: 3)
      expect(page).to have_content('Page 2 of 2 (3 out of 28)')
    end

    it 'sorts by username on the backend' do
      visit "/campaigns/#{campaign.slug}/users"
      find('#users_table th[data-sort="username"]').click
      expect(page).to have_selector('#users_table th[data-sort="username"].asc')
      expect(page.find(:xpath, '//table[@id="users_table"]/tbody/tr[1]'))
        .to have_content('AliceEditor')

      find('#users_table th[data-sort="username"]').click
      expect(page).to have_selector('#users_table th[data-sort="username"].desc')
      expect(page.find(:xpath, '//table[@id="users_table"]/tbody/tr[1]'))
        .to have_content('CharlieWiki')
    end
  end
end
