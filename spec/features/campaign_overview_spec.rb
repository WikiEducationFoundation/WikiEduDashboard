# frozen_string_literal: true

require 'rails_helper'

module ResetLocale
  RSpec.configuration.before do
    I18n.locale = 'en'
  end
end

describe 'campaign overview page', type: :feature, js: true do
  let(:slug)  { 'spring_2016' }
  let(:user)  { create(:user) }
  let(:wiki) { Wiki.get_or_create(project: 'wikipedia', language: 'en') }
  let(:wikidata) { Wiki.get_or_create(project: 'wikidata', language: nil) }
  let(:campaign) do
    create(:campaign,
           title: 'Spring 2016 campaign',
           slug:,
           description: 'This is the best campaign')
  end
  campaign_course_count = 10

  describe 'header' do
    before do
      stub_wiki_validation
      campaign_two = create(:campaign_two)

      (1..campaign_course_count).each do |i|
        course1 = create(:course,
                         id: i,
                         title: "course #{i}",
                         slug: "school/course_#{i}_(term)",
                         start: '2014-01-01'.to_date,
                         end: Time.zone.today + 2.days)
        course1.campaigns << campaign
        course2 = create(:course,
                         id: (i + campaign_course_count),
                         title: "course #{i + campaign_course_count}",
                         slug: "school/course_#{i + campaign_course_count}_(term)",
                         start: '2014-01-01'.to_date,
                         end: Time.zone.today + 2.days)
        course2.campaigns << campaign_two

        # STUDENTS, one per course
        create(:user, username: "user#{i}", id: i, trained: true)
        create(:courses_user,
               id: i,
               course_id: i,
               user_id: i,
               role: CoursesUsers::Roles::STUDENT_ROLE)

        # INSTRUCTORS, one per course
        create(:user, username: "instructor#{i}", id: i + campaign_course_count, trained: true)
        create(:courses_user,
               id: i + campaign_course_count,
               course_id: i,
               user_id: i + campaign_course_count,
               role: CoursesUsers::Roles::INSTRUCTOR_ROLE)
        # The instructors are also enrolled as students.
        create(:courses_user,
               id: i + (campaign_course_count * 2),
               course_id: i,
               user_id: i + campaign_course_count,
               role: CoursesUsers::Roles::STUDENT_ROLE)

        create(:course_wiki_timeslice, course: course1, wiki:, character_sum: 9,
               references_count: 2, revision_count: 1, start: 6.days.ago, end: 5.days.ago)
        # Wikidata characters are not prose, so they must not reach the word count.
        create(:course_wiki_timeslice, course: course1, wiki: wikidata, character_sum: 50_000,
               references_count: 0, revision_count: 1, start: 5.days.ago, end: 4.days.ago)
        create(:course_wiki_timeslice, course: course2, wiki:, character_sum: 12,
               references_count: 3, revision_count: 1, start: 6.days.ago, end: 5.days.ago)
        article = create(:article,
                         id: i,
                         title: 'Selfie',
                         namespace: 0)
        create(:articles_course,
               course_id: course1.id,
               article_id: article.id,
               first_revision: 6.days.ago,
               average_views: 5)
      end
      Course.all.each(&:update_cache_from_timeslices)
    end

    it 'displays stats accurately' do
      login_as(create(:admin))
      visit "/campaigns/#{campaign.slug}/refresh"
      expect(page).to have_content I18n.t('campaign.refresh_campaign_stats')
      visit "/campaigns/#{campaign.slug}/overview"
      # Number of courses
      course_count = Campaign.find(campaign.id).courses.count
      stat_text = "#{course_count}\n#{I18n.t('courses.course_description')}"
      expect(page).to have_css('.stat-display', text: stat_text)

      # Number of students
      # one non-instructor student per course and one instructor-student per course
      student_count = campaign_course_count * 2
      stat_text = "#{student_count}\n#{I18n.t('courses.students')}"
      expect(page).to have_css('.stat-display', text: stat_text)

      # Words added, counting the Wikipedia characters only
      word_count = WordCount.from_characters(campaign_course_count * 9)
      stat_text = "#{word_count}\n#{I18n.t('metrics.word_count')}"
      expect(page).to have_css('.stat-display', text: stat_text)

      # References added
      references_count = campaign.courses.sum(:references_count)
      stat_text = "#{references_count}\n#{I18n.t('metrics.references_count')}"
      expect(page).to have_css('.stat-display', text: stat_text)

      # Views
      view_count = campaign.courses.sum(:view_sum)
      stat_text = "#{view_count}\n#{I18n.t('metrics.view_count_description')}"
      expect(page).to have_css('.stat-display', text: stat_text)

      expect(page).to be_axe_clean
    end

    describe 'non-default locales' do
      include ResetLocale

      it 'switches languages' do
        visit "/campaigns/#{campaign.slug}/overview?locale=qqq"
        expect(page).to have_css('.stat-display', text: 'Long label for the number')
      end

      it 'falls back when locale is not available' do
        visit "/campaigns/#{campaign.slug}/overview?locale=aa"
        expect(page).to have_css('.stat-display', text: "20\nStudents")
      end

      # TODO: Test somewhere that has access to the request.
      # it 'gets preferred language from header' do
      #   request.env['HTTP_ACCEPT_LANGUAGE'] = 'es-MX,fr'
      #   get ':index'
      #   expect(response).to have_content '10 Estudiantes'
      # end
    end
  end

  context 'as an user' do
    it 'does not show the edit buttons' do
      login_as(user, scope: user)
      visit "/campaigns/#{campaign.slug}"
      expect(page).to have_no_css('.rails_editable-edit')
      expect(page).to have_no_css('.campaign-create')
    end
  end

  describe 'the download modal' do
    let(:checkbox_label) { I18n.t('campaign.data_include_private_courses') }

    def open_download_modal
      visit "/campaigns/#{campaign.slug}/overview"
      click_button I18n.t('courses.download_stats_data')
      expect(page).to have_content I18n.t('campaign.data_download_info')
    end

    it 'offers private courses to an organizer of the campaign' do
      create(:campaigns_user, user:, campaign:, role: CampaignsUsers::Roles::ORGANIZER_ROLE)
      login_as(user)
      open_download_modal
      expect(page).to have_field(checkbox_label, type: 'checkbox')
    end

    it 'offers private courses to an admin' do
      login_as(create(:admin))
      open_download_modal
      expect(page).to have_field(checkbox_label, type: 'checkbox')
    end

    it 'does not offer them to another signed-in user' do
      login_as(user)
      open_download_modal
      expect(page).to have_no_field(checkbox_label)
    end
  end

  context 'as a campaign organizer' do
    before do
      create(:campaigns_user, user_id: user.id, campaign_id: campaign.id,
                              role: CampaignsUsers::Roles::ORGANIZER_ROLE)
      login_as(user, scope: :user)
      visit "/campaigns/#{campaign.slug}/edit"
    end

    describe 'campaign description' do
      it 'shows the description input field when in edit mode' do
        find('.campaign-description .rails_editable-edit').click
        find('#campaign_description', visible: false)
      end

      it 'updates the campaign when you click save' do
        new_description = 'This is my new description'
        find('.campaign-description .rails_editable-edit').click
        fill_in('campaign_description', with: new_description)
        find('.campaign-description .rails_editable-save').click
        expect(page).to have_content(I18n.t('campaign.campaign_updated'))
        expect(campaign.reload.description).to eq(new_description)
      end
    end

    describe 'campaign details' do
      it 'shows add organizers button and title field when in edit mode' do
        find('.campaign-details .rails_editable-edit').click
        find('.campaign-details .button.plus', visible: true)
        find('#campaign_title', visible: false)
      end

      it 'updates the campaign when you click save' do
        new_title = 'My even more awesome campaign 2016'
        find('.campaign-details .rails_editable-edit').click
        fill_in('campaign_title', with: new_title)
        find('.campaign-details .rails_editable-save').click
        expect(page).to have_content(I18n.t('campaign.campaign_updated'))
        expect(campaign.reload.title).to eq(new_title)
      end

      it 'shows an error if you try to add a nonexistent user as an organizer' do
        find('.campaign-details .rails_editable-edit').click
        find('.campaign-details .button.plus').click
        username = 'Nonexistent user'
        fill_in('username', with: username)
        find('.add-organizer-button').click
        expect(page).to have_content(I18n.t('courses.error.user_exists', username:))
        expect(campaign.reload.organizers.collect(&:username)).not_to include(username)
      end

      context 'start and end dates' do
        it "hides the start and end dates unless the 'Use start and end dates' is checked" do
          find('.campaign-details .rails_editable-edit').click
          find('#campaign_start', visible: false)
          find('#use_dates').click
          find('#campaign_start', visible: false)
        end

        it 'shows an error for invalid dates' do
          find('.campaign-details .rails_editable-edit').click
          find('#use_dates').click
          fill_in('campaign_start', with: '2016-01-10'.to_date)
          # fill_in('campaign_end', with: 'Invalid date')
          find('.campaign-details .rails_editable-save').click
          expect(page).to have_content(I18n.t('error.invalid_date', key: 'End'))
          find('#campaign_end', visible: true) # field with the error should be visible
        end

        it 'updates the date fields properly, and unsets if #use_dates is unchecked' do
          find('.campaign-details .rails_editable-edit').click
          find('#use_dates').click
          fill_in('campaign_start', with: '2016-01-10'.to_date)
          fill_in('campaign_end', with: '2016-02-10'.to_date)
          find('.campaign-details .rails_editable-save').click
          expect(page).to have_content I18n.t('campaign.campaign_updated')
          expect(campaign.reload.start).to eq(Time.zone.parse('2016-01-10 00:00:00'))
          expect(campaign.end).to be_within(1.second).of(Time.zone.parse('2016-02-10 23:59:59'))
          click_button 'Edit'
          find('.campaign-details .rails_editable-edit').click
          find('#use_dates').click # uncheck
          find('#campaign_start', visible: false)
          find('.campaign-details .rails_editable-save').click
          expect(page).to have_content I18n.t('campaign.campaign_updated')
          find('.campaign-start', visible: false)
          expect(campaign.reload.start).to be_nil
          expect(campaign.end).to be_nil
        end
      end
    end

    describe 'campaign deletion' do
      it 'deletes the campaign when you click on delete' do
        accept_prompt(with: campaign.title) do
          find('.campaign-delete .button').click
        end
        expect(page).to have_content(I18n.t('campaign.campaign_deleted', title: campaign.title))
        expect(Campaign.find_by(slug: campaign.slug)).to be_nil
      end

      it 'throws an error if you enter the wrong campaign title when trying to delete it' do
        wrong_title = 'Not the title of the campaign'
        accept_alert do
          accept_alert(with: wrong_title) do
            find('.campaign-delete .button').click
          end
        end
      end
    end
  end
end
