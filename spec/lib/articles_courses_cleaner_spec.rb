# frozen_string_literal: true

require 'rails_helper'
require "#{Rails.root}/lib/articles_courses_cleaner"
require "#{Rails.root}/lib/timeslice_manager"

describe ArticlesCoursesCleaner do
  let(:enwiki) { Wiki.get_or_create(project: 'wikipedia', language: 'en') }
  let(:wikidata) { Wiki.get_or_create(project: 'wikidata', language: nil) }
  let(:start) { '2024-01-01'.to_datetime }
  let(:course) { create(:course, start:, end: '2024-04-20') }
  let(:manager) { TimesliceManager.new(course) }
  let(:article1) { create(:article, wiki: enwiki) }
  let(:article2) { create(:article, wiki: wikidata) }
  let(:article3) { create(:article, wiki: wikidata, namespace: 3) }
  let(:article4) { create(:article, wiki: wikidata) }

  before { stub_const('TimesliceManager::TIMESLICE_DURATION', 86400) }

  describe '#reset_excluded' do
    let(:user) { create(:user) }
    let(:articles) { Article.where(id: article1.id) }

    before do
      stub_wiki_validation
      manager.create_timeslices_for_new_course_wiki_records([enwiki])
      create(:articles_course, course:, article: article1)
      create(:article_course_timeslice, course:, article: article1,
             start: '2024-01-10', end: '2024-01-11')
      create(:article_course_user_wiki_timeslice, course:, article: article1, user:,
             wiki: enwiki, start: '2024-01-10', end: '2024-01-11')
    end

    context 'when the course uses ACUWT' do
      before do
        course.add_flag(key: :use_acuwt)
      end

      it 'marks timeslices for reaggregation and keeps ACUWT records' do
        described_class.new(course).reset_excluded(articles)

        expect(course.articles_courses.where(article: article1)).to be_empty
        # The article course timeslice is left for the reaggregation pass to rewrite from the
        # kept ACUWT rows, which is what applies the exclusion
        expect(course.article_course_timeslices.where(article: article1).count).to eq(1)
        timeslice = course.course_wiki_timeslices.find_by(wiki: enwiki, start: '2024-01-10')
        expect(timeslice.needs_reaggregation).to eq(true)
        expect(timeslice.needs_update).to eq(false)
        acuwt = ArticleCourseUserWikiTimeslice.where(course:, article: article1)
        expect(acuwt.count).to eq(1)
        expect(acuwt.first.needs_update).to eq(false)
      end
    end
  end

  describe '#reset_included' do
    let(:user) { create(:user) }
    let(:articles) { Article.where(id: article1.id) }

    before do
      stub_wiki_validation
      manager.create_timeslices_for_new_course_wiki_records([enwiki])
      create(:article_course_timeslice, course:, article: article1,
             start: '2024-01-10', end: '2024-01-11')
      create(:article_course_user_wiki_timeslice, course:, article: article1, user:,
             wiki: enwiki, start: '2024-01-10', end: '2024-01-11')
    end

    context 'when the course uses ACUWT' do
      before do
        course.add_flag(key: :use_acuwt)
      end

      it 'creates articles_courses and marks ACUWT records as needs_update' do
        described_class.new(course).reset_included(articles)

        expect(course.articles_courses.where(article: article1)).not_to be_empty
        expect(ArticleCourseUserWikiTimeslice.find_by(course:, article: article1).needs_update)
          .to eq(true)
        timeslice = course.course_wiki_timeslices.find_by(wiki: enwiki, start: '2024-01-10')
        expect(timeslice.needs_update).to eq(false)
      end
    end
  end

  describe '#reset_specific_articles' do
    let(:user) { create(:user) }
    let(:articles) { Article.where(id: article1.id) }

    before do
      stub_wiki_validation
      manager.create_timeslices_for_new_course_wiki_records([enwiki])
      create(:articles_course, course:, article: article1)
      create(:article_course_timeslice, course:, article: article1,
             start: '2024-01-10', end: '2024-01-11')
      create(:article_course_user_wiki_timeslice, course:, article: article1, user:,
             wiki: enwiki, start: '2024-01-10', end: '2024-01-11')
    end

    context 'when the course uses ACUWT' do
      before do
        course.add_flag(key: :use_acuwt)
      end

      it 'marks the covering CWT for re-fetch and deletes the period ACUWT and ACT rows' do
        described_class.reset_specific_articles(course, articles)

        timeslice = course.course_wiki_timeslices.find_by(wiki: enwiki, start: '2024-01-10')
        expect(timeslice.needs_update).to eq(true)
        expect(timeslice.needs_reaggregation).to eq(false)
        expect(ArticleCourseUserWikiTimeslice.where(course:, article: article1)).to be_empty
        expect(course.article_course_timeslices.where(article: article1)).to be_empty
      end

      it 'removes articles courses records' do
        described_class.reset_specific_articles(course, articles)

        expect(course.articles_courses.where(article: article1)).to be_empty
      end
    end
  end

  describe '.clean_articles_courses_for_wiki_ids' do
    before do
      stub_wiki_validation
      create(:articles_course, course:, article: article1)
      create(:articles_course, course:, article: article2)
      create(:articles_course, course:, article: article3)
    end

    it 'removes ArticlesCourses that belong to a deleted wiki' do
      expect(course.articles_courses.size).to eq(3)
      # Wikidata courses_wikis record was deleted
      described_class.clean_articles_courses_for_wiki_ids(course, wikidata.id)
      expect(course.articles_courses.size).to eq(1)
    end
  end

  describe '.clean_articles_courses_for_user_ids' do
    before do
      stub_wiki_validation
      create(:articles_course, course:, article: article1, user_ids: [1, 45])
      create(:articles_course, course:, article: article3, user_ids: [47, 45, 5])
      create(:articles_course, course:, article: article2, user_ids: [455])
      create(:article_course_timeslice, course:, article: article1)
      create(:article_course_timeslice, course:, article: article2)
      create(:article_course_timeslice, course:, article: article3)
    end

    it 'removes ArticlesCourses and their timeslices that were edited only by removed users' do
      expect(course.article_course_timeslices.size).to eq(3)
      expect(course.articles_courses.size).to eq(3)
      # User ids 5, 45 and 47 were deleted
      described_class.clean_articles_courses_for_user_ids(course, [5, 45, 47])
      expect(course.article_course_timeslices.size).to eq(2)
      expect(course.articles_courses.size).to eq(2)
      expect(course.articles_courses.first.user_ids).to eq([1, 45])
      expect(course.articles_courses.second.user_ids).to eq([455])
    end
  end

  describe '.clean_articles_courses_prior_to_course_start' do
    let(:user) { create(:user) }

    before do
      stub_wiki_validation
      [article1, article2, article3, article4].each do |article|
        create(:articles_course, course:, article:)
      end

      # The ACUWT rows left after deleting those prior to the new start date:
      # article 1 has none, article 2 has live revisions and article 3 only has
      # system revisions.
      create(:article_course_user_wiki_timeslice, course:, article: article2, user:,
             wiki: wikidata, start: start + 10.days, end: start + 11.days, revision_count: 1)
      create(:article_course_user_wiki_timeslice, course:, article: article3, user:,
             wiki: wikidata, start: start + 10.days, end: start + 11.days, revision_count: 0)

      create(:article_course_timeslice, course:, article: article1, start:,
             end: start + 1.day, user_ids: [user.id])
      create(:article_course_timeslice, course:, article: article2, start:,
             end: start + 1.day, user_ids: [user.id])
      create(:article_course_timeslice, course:, article: article2, start: start + 10.days,
             end: start + 11.days, user_ids: [user.id])
      create(:article_course_timeslice, course:, article: article3, start: start + 10.days,
             end: start + 11.days)

      course.update(start: '2024-01-10')
      # Article 4 had no ACUWT rows deleted, so it is not passed
      article_ids = [article1.id, article2.id, article3.id]
      described_class.clean_articles_courses_prior_to_course_start(course, article_ids)
    end

    it 'removes articles courses of given articles without live revisions left' do
      expect(course.articles_courses.pluck(:article_id))
        .to contain_exactly(article2.id, article4.id)
    end

    it 'removes article course timeslices of removed articles and prior to the start date' do
      expect(course.article_course_timeslices.pluck(:article_id, :start))
        .to contain_exactly([article2.id, start + 10.days])
    end
  end

  describe '.clean_articles_courses_after_course_end' do
    let(:user) { create(:user) }

    before do
      stub_wiki_validation
      [article1, article2, article3, article4].each do |article|
        create(:articles_course, course:, article:)
      end

      # The ACUWT rows left after deleting those after the new end date:
      # article 1 has none, article 2 has live revisions and article 3 only has
      # system revisions.
      create(:article_course_user_wiki_timeslice, course:, article: article2, user:,
             wiki: wikidata, start:, end: start + 1.day, revision_count: 1)
      create(:article_course_user_wiki_timeslice, course:, article: article3, user:,
             wiki: wikidata, start:, end: start + 1.day, revision_count: 0)

      create(:article_course_timeslice, course:, article: article1, start: '2024-04-11',
             end: '2024-04-12', user_ids: [user.id])
      create(:article_course_timeslice, course:, article: article2, start:,
             end: start + 1.day, user_ids: [user.id])
      create(:article_course_timeslice, course:, article: article2, start: '2024-04-11',
             end: '2024-04-12', user_ids: [user.id])
      create(:article_course_timeslice, course:, article: article3, start:,
             end: start + 1.day)

      course.update(end: '2024-04-10')
      # Article 4 had no ACUWT rows deleted, so it is not passed
      article_ids = [article1.id, article2.id, article3.id]
      described_class.clean_articles_courses_after_course_end(course, article_ids)
    end

    it 'removes articles courses of given articles without live revisions left' do
      expect(course.articles_courses.pluck(:article_id))
        .to contain_exactly(article2.id, article4.id)
    end

    it 'removes article course timeslices of removed articles and after the end date' do
      expect(course.article_course_timeslices.pluck(:article_id, :start))
        .to contain_exactly([article2.id, start])
    end
  end

end
