# frozen_string_literal: true

require 'rails_helper'
require "#{Rails.root}/lib/timeslice_manager"

describe UpdateTimeslicesCourseDate do
  # Use basic_course to not override the end datetime with end_of_day
  let(:start) { '2021-01-24'.to_datetime }
  let(:course) do
    create(:basic_course, start:, end: '2021-01-30', flags: { use_acuwt: true })
  end
  let(:enwiki) { Wiki.get_or_create(language: 'en', project: 'wikipedia') }
  let(:updater) { described_class.new(course).run }
  let(:user1) { create(:user, username: 'Ragesoss') }
  let(:user2) { create(:user, username: 'Oleryhlolsson') }
  let(:manager) { TimesliceManager.new(course) }
  let(:article1) { create(:article, wiki: enwiki) }
  let(:article2) { create(:article, wiki: enwiki) }

  before do
    stub_wiki_validation
    stub_const('TimesliceManager::TIMESLICE_DURATION', 86400)
    # Add two users
    course.campaigns << Campaign.first
    JoinCourse.new(course:, user: user1, role: 0)
    JoinCourse.new(course:, user: user2, role: 0)
    manager.create_timeslices_for_new_course_wiki_records([enwiki])
    # Add articles courses and timeslices manually
    create(:articles_course, course:, article: article1, user_ids: [user1.id])
    create(:articles_course, course:, article: article2, user_ids: [user1.id, user2.id])

    create(:article_course_timeslice, course:, article: article1, start:, end: start + 1.day,
           user_ids: [user1.id])
    create(:article_course_timeslice, course:, article: article2, start: start + 6.days,
           end: start + 7.days, user_ids: [user1.id])
    create(:course_user_wiki_timeslice, course:, user: user1, wiki: enwiki,
           start:, end: start + 1.day)
    create(:course_user_wiki_timeslice, course:, user: user1, wiki: enwiki,
           start: start + 3.days, end: start + 4.days)
    create(:course_user_wiki_timeslice, course:, user: user1, wiki: enwiki,
           start: start + 6.days, end: start + 7.days)
    create(:article_course_user_wiki_timeslice, course:, article: article1, user: user1,
           wiki: enwiki, start:, end: start + 1.day, revision_count: 1)
    create(:article_course_user_wiki_timeslice, course:, article: article1, user: user1,
           wiki: enwiki, start: start + 3.days, end: start + 4.days, revision_count: 1)
    create(:article_course_user_wiki_timeslice, course:, article: article2, user: user1,
           wiki: enwiki, start: start + 6.days, end: start + 7.days, revision_count: 1)
  end

  context 'when the start date changed to a previous date' do
    before do
      course.update(start: '2021-01-20')
    end

    it 'adds new timeslices that needs_update' do
      # There are two users, two articles and one wiki
      expect(course.course_wiki_timeslices.count).to eq(7)
      expect(course.course_wiki_timeslices.needs_update.count).to eq(0)
      expect(course.course_user_wiki_timeslices.count).to eq(3)
      expect(course.article_course_timeslices.count).to eq(2)

      described_class.new(course).run
      # Course wiki timeslices from 2021-01-20 to 2021-01-24 were added
      expect(course.course_wiki_timeslices.count).to eq(11)
      expect(course.course_wiki_timeslices.needs_update.count).to eq(4)
      expect(course.course_user_wiki_timeslices.count).to eq(3)
      expect(course.article_course_timeslices.count).to eq(2)
    end
  end

  context 'when the start date changed to a later date' do
    before do
      # After every edit to article 1
      course.update(start: '2021-01-28')
    end

    it 'deletes timeslices and article courses' do
      # There are two users, two articles and one wiki
      expect(course.course_wiki_timeslices.count).to eq(7)
      # When updating the start date, the timeslice is marked as needs_update
      expect(course.course_wiki_timeslices.needs_update.count).to eq(1)
      expect(course.course_user_wiki_timeslices.count).to eq(3)
      expect(course.article_course_timeslices.count).to eq(2)
      expect(course.articles_courses.count).to eq(2)

      described_class.new(course).run
      # Timeslices from 2021-01-24 to 2021-01-28 were deleted
      expect(course.course_wiki_timeslices.count).to eq(3)
      expect(course.course_wiki_timeslices.needs_update.count).to eq(1)
      expect(course.course_user_wiki_timeslices.count).to eq(1)
      expect(ArticleCourseUserWikiTimeslice.where(course:).count).to eq(1)
      # Article course for article 1 was deleted
      expect(course.articles_courses.count).to eq(1)
      expect(course.article_course_timeslices.count).to eq(1)
    end
  end

  context 'when the end date changed to the next date' do
    before do
      course.update(end: '2021-01-31')
    end

    it 'adds new timeslices that needs_update' do
      # There are two users, two articles and one wiki
      expect(course.course_wiki_timeslices.count).to eq(7)
      expect(course.course_wiki_timeslices.needs_update.count).to eq(0)
      expect(course.course_user_wiki_timeslices.count).to eq(3)
      expect(course.article_course_timeslices.count).to eq(2)

      described_class.new(course).run
      # Timeslice for 2021-01-31 was added
      expect(course.course_wiki_timeslices.count).to eq(8)
      expect(course.course_wiki_timeslices.needs_update.count).to eq(2)
      expect(course.course_user_wiki_timeslices.count).to eq(3)
      expect(course.article_course_timeslices.count).to eq(2)
    end
  end

  context 'when the end date changed to a later date' do
    before do
      course.update(end: '2021-02-11')
    end

    it 'adds new timeslices that needs_update' do
      # There are two users, two articles and one wiki
      expect(course.course_wiki_timeslices.count).to eq(7)
      expect(course.course_wiki_timeslices.needs_update.count).to eq(0)
      expect(course.course_user_wiki_timeslices.count).to eq(3)
      expect(course.article_course_timeslices.count).to eq(2)

      described_class.new(course).run
      # Timeslices from 2021-01-30 to 2021-02-11 were added
      expect(course.course_wiki_timeslices.count).to eq(19)
      expect(course.course_wiki_timeslices.needs_update.count).to eq(13)
      expect(course.course_user_wiki_timeslices.count).to eq(3)
      expect(course.article_course_timeslices.count).to eq(2)
    end
  end

  context 'when the end date changed to a previous date' do
    before do
      course.update(end: '2021-01-29')
    end

    it 'deletes timeslices and article courses' do
      # There are two users, two articles and one wiki
      expect(course.course_wiki_timeslices.count).to eq(7)
      # When updating the start date, the timeslice is marked as needs_update
      expect(course.course_wiki_timeslices.needs_update.count).to eq(1)
      expect(course.course_user_wiki_timeslices.count).to eq(3)
      expect(course.article_course_timeslices.count).to eq(2)
      expect(course.articles_courses.count).to eq(2)

      described_class.new(course).run
      # Timeslices for 2021-01-30 were deleted
      expect(course.course_wiki_timeslices.count).to eq(6)
      expect(course.course_wiki_timeslices.needs_update.count).to eq(1)
      expect(course.course_user_wiki_timeslices.count).to eq(2)
      expect(ArticleCourseUserWikiTimeslice.where(course:).count).to eq(2)
      # Article course for article 2 was deleted
      expect(course.articles_courses.count).to eq(1)
      expect(course.article_course_timeslices.count).to eq(1)
    end
  end

  context 'when the course was entirely moved backward' do
    before do
      course.update(start: '2020-02-10')
      course.update(end: '2020-02-20')
    end

    it 'deletes existing timeslices and create new ones' do
      # There are two users, two articles and one wiki
      expect(course.course_wiki_timeslices.count).to eq(7)
      expect(course.course_wiki_timeslices.needs_update.count).to eq(0)
      expect(course.course_user_wiki_timeslices.count).to eq(3)
      expect(course.article_course_timeslices.count).to eq(2)

      described_class.new(course).run
      # Timeslices from old period were deleted and new ones were created
      expect(course.course_wiki_timeslices.count).to eq(11)
      expect(course.course_wiki_timeslices.needs_update.count).to eq(11)
      expect(course.course_user_wiki_timeslices.count).to eq(0)
      expect(course.article_course_timeslices.count).to eq(0)
      expect(ArticleCourseUserWikiTimeslice.where(course:).count).to eq(0)
    end
  end

  context 'when the course was entirely moved forward' do
    before do
      course.update(start: '2022-02-10')
      course.update(end: '2022-02-20')
    end

    it 'deletes existing timeslices and create new ones' do
      # There are two users, two articles and one wiki
      expect(course.course_wiki_timeslices.count).to eq(7)
      expect(course.course_wiki_timeslices.needs_update.count).to eq(0)
      expect(course.course_user_wiki_timeslices.count).to eq(3)
      expect(course.article_course_timeslices.count).to eq(2)

      described_class.new(course).run
      # Timeslices from old period were deleted and new ones were created
      expect(course.course_wiki_timeslices.count).to eq(11)
      expect(course.course_wiki_timeslices.needs_update.count).to eq(11)
      expect(course.course_user_wiki_timeslices.count).to eq(0)
      expect(course.article_course_timeslices.count).to eq(0)
      expect(ArticleCourseUserWikiTimeslice.where(course:).count).to eq(0)
    end
  end

  # The new wiki already has timeslices for the new period (UpdateTimeslicesCourseWiki
  # runs first), so the change is only drastic for the existing wiki.
  context 'when the course was entirely moved backward and a wiki was added' do
    let(:eswiki) { Wiki.get_or_create(language: 'es', project: 'wikipedia') }

    before do
      course.update(start: '2020-02-10')
      course.update(end: '2020-02-20')
      course.wikis << eswiki
      manager.create_timeslices_for_new_course_wiki_records([eswiki])
    end

    it 'deletes existing timeslices and create new ones for the existing wiki' do
      expect(course.course_wiki_timeslices.where(wiki: enwiki).count).to eq(7)

      described_class.new(course).run
      # Timeslices from old period were deleted and new ones were created
      enwiki_timeslices = course.course_wiki_timeslices.where(wiki: enwiki)
      expect(enwiki_timeslices.count).to eq(11)
      expect(enwiki_timeslices.needs_update.count).to eq(11)
      expect(enwiki_timeslices.minimum(:start)).to eq('2020-02-10'.to_datetime)
      expect(course.course_user_wiki_timeslices.count).to eq(0)
      expect(course.article_course_timeslices.count).to eq(0)
      expect(ArticleCourseUserWikiTimeslice.where(course:).count).to eq(0)
    end
  end

  # The new wiki already has timeslices for the new period (UpdateTimeslicesCourseWiki
  # runs first), so the change is only drastic for the existing wiki.
  context 'when the course was entirely moved forward and a wiki was added' do
    let(:eswiki) { Wiki.get_or_create(language: 'es', project: 'wikipedia') }

    before do
      course.update(start: '2022-02-10')
      course.update(end: '2022-02-20')
      course.wikis << eswiki
      manager.create_timeslices_for_new_course_wiki_records([eswiki])
    end

    it 'deletes existing timeslices and create new ones for the existing wiki' do
      expect(course.course_wiki_timeslices.where(wiki: enwiki).count).to eq(7)

      described_class.new(course).run
      # Timeslices from old period were deleted and new ones were created
      enwiki_timeslices = course.course_wiki_timeslices.where(wiki: enwiki)
      expect(enwiki_timeslices.count).to eq(11)
      expect(enwiki_timeslices.needs_update.count).to eq(11)
      expect(enwiki_timeslices.minimum(:start)).to eq('2022-02-10'.to_datetime)
      expect(course.course_user_wiki_timeslices.count).to eq(0)
      expect(course.article_course_timeslices.count).to eq(0)
      expect(ArticleCourseUserWikiTimeslice.where(course:).count).to eq(0)
    end
  end
end
