# frozen_string_literal: true

require 'rails_helper'
require "#{Rails.root}/lib/timeslice_manager"

describe UpdateTimeslicesUntrackedArticle do
  let(:start) { '2021-01-24'.to_datetime }
  let(:course) { create(:course, start:, end: '2021-01-30', flags: { use_acuwt: true }) }
  let(:enwiki) { Wiki.get_or_create(language: 'en', project: 'wikipedia') }
  let(:user1) { create(:user, username: 'Ragesoss') }
  let(:user2) { create(:user, username: 'Oleryhlolsson') }
  let(:manager) { TimesliceManager.new(course) }
  let(:article1) { create(:article, wiki: enwiki) }
  let(:article2) { create(:article, wiki: enwiki) }

  before do
    stub_wiki_validation
    stub_const('TimesliceManager::TIMESLICE_DURATION', 86400)
    course.campaigns << Campaign.first
    JoinCourse.new(course:, user: user1, role: CoursesUsers::Roles::STUDENT_ROLE)
    JoinCourse.new(course:, user: user2, role: CoursesUsers::Roles::STUDENT_ROLE)
    manager.create_timeslices_for_new_course_wiki_records([enwiki])
    create(:articles_course, course:, article: article1)
    create(:articles_course, course:, article: article2)
    # ACUWT rows: article1 at start (user1), article2 at start (user1) and start+1.day (user2)
    create(:article_course_user_wiki_timeslice,
           course:, article: article1, user: user1, wiki: enwiki,
           start:, end: start + 1.day)
    create(:article_course_user_wiki_timeslice,
           course:, article: article2, user: user1, wiki: enwiki,
           start:, end: start + 1.day)
    create(:article_course_user_wiki_timeslice,
           course:, article: article2, user: user2, wiki: enwiki,
           start: start + 1.day, end: start + 2.days)
    # ACT rows for both articles
    create(:article_course_timeslice, course:, article: article1, start:)
    create(:article_course_timeslice, course:, article: article2, start:)
    create(:article_course_timeslice, course:, article: article2, start: start + 1.day)
    # CUWT rows for the periods covered by article2
    create(:course_user_wiki_timeslice,
           course:, user: user1, wiki: enwiki, start:, end: start + 1.day)
    create(:course_user_wiki_timeslice,
           course:, user: user2, wiki: enwiki,
           start: start + 1.day, end: start + 2.days)
  end

  context 'when an article is untracked' do
    before do
      ArticlesCourses.find_by(course:, article: article2).update(tracked: false)
    end

    it 'sets needs_reaggregation and marks ACUWT as untracked' do
      expect(course.course_wiki_timeslices.where(needs_reaggregation: true).count).to eq(0)
      expect(course.article_course_timeslices.count).to eq(3)
      expect(CourseUserWikiTimeslice.where(course:).count).to eq(2)
      expect(ArticleCourseUserWikiTimeslice
               .where(course:, tracked: false).count).to eq(0)

      described_class.new(course).run

      # CWT marked for reaggregation for the two periods covered by article2's ACUWT rows
      expect(course.course_wiki_timeslices.where(needs_reaggregation: true).count).to eq(2)
      # ACT and CUWT rows are left for the reaggregation pass to rewrite from the kept
      # ACUWT rows, whose tracked flag is what applies the exclusion
      expect(course.article_course_timeslices.count).to eq(3)
      expect(CourseUserWikiTimeslice.where(course:).count).to eq(2)
      # ACUWT rows for article2 marked as untracked; article1's row unaffected
      expect(ArticleCourseUserWikiTimeslice
               .where(course:, tracked: false).count).to eq(2)
      expect(ArticleCourseUserWikiTimeslice
               .where(course:, tracked: true).count).to eq(1)
    end
  end

  context 'when an article is re-tracked' do
    before do
      # Simulate article2 having been previously untracked
      ArticleCourseUserWikiTimeslice.where(course:, article: article2)
                                    .update_all(tracked: false) # rubocop:disable Rails/SkipsModelValidations
    end

    it 'sets needs_reaggregation and marks ACUWT as tracked' do
      expect(course.course_wiki_timeslices.where(needs_reaggregation: true).count).to eq(0)
      expect(course.article_course_timeslices.count).to eq(3)
      expect(ArticleCourseUserWikiTimeslice
               .where(course:, tracked: false).count).to eq(2)

      described_class.new(course).run

      # CWT marked for reaggregation for the two periods covered by article2's ACUWT rows
      expect(course.course_wiki_timeslices.where(needs_reaggregation: true).count).to eq(2)
      # ACT and CUWT rows are left for the reaggregation pass to rewrite from the kept
      # ACUWT rows, whose tracked flag is what applies the re-inclusion
      expect(course.article_course_timeslices.count).to eq(3)
      expect(CourseUserWikiTimeslice.where(course:).count).to eq(2)
      # All ACUWT rows now tracked
      expect(ArticleCourseUserWikiTimeslice
               .where(course:, tracked: false).count).to eq(0)
      expect(ArticleCourseUserWikiTimeslice
               .where(course:, tracked: true).count).to eq(3)
    end
  end
end
