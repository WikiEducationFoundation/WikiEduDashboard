# frozen_string_literal: true

# == Schema Information
#
# Table name: course_wiki_timeslices
#
#  id                   :bigint           not null, primary key
#  course_id            :integer          not null
#  wiki_id              :integer          not null
#  start                :datetime
#  end                  :datetime
#  character_sum        :integer          default(0)
#  references_count     :integer          default(0)
#  revision_count       :integer          default(0)
#  stats                :text(65535)
#  last_mw_rev_datetime :datetime
#  needs_update         :boolean          default(FALSE)
#  created_at           :datetime         not null
#  updated_at           :datetime         not null
#  mw_rev_count         :integer          default(0)
#  needs_reaggregation  :boolean          default(FALSE)
#
require 'rails_helper'
require "#{Rails.root}/lib/timeslice_manager"

describe CourseWikiTimeslice, type: :model do
  let(:wiki) { Wiki.get_or_create(language: 'en', project: 'wikipedia') }
  let(:article) { create(:article, id: 1, namespace: 0) }
  let(:course) do
    create(:course, start: Time.zone.today - 1.month, end: Time.zone.today + 1.month)
  end
  let(:start) { 10.days.ago.beginning_of_day }
  let(:end) { 9.days.ago.beginning_of_day }

  before do
    stub_const('TimesliceManager::TIMESLICE_DURATION', 86400)

    create(:user, id: 1, username: 'Ragesoss')
    create(:user, id: 2, username: 'Gatoespecie')

    create(:articles_course, id: 1, article_id: 1, course:)

    create(:courses_user, id: 1, course:, user_id: 1)
    create(:courses_user, id: 2, course:, user_id: 2)
    create(:courses_user, id: 3, course:, user_id: 2,
role: CoursesUsers::Roles::INSTRUCTOR_ROLE)
  end

  describe '#update_cache_from_acuwt' do
    context 'when course.use_acuwt? is true' do
      let(:timeslice_end) { send(:end) }

      before do
        course.add_flag(key: :use_acuwt)
        TimesliceManager.new(course).create_timeslices_for_new_course_wiki_records([wiki])
        create(:article_course_user_wiki_timeslice, course:, wiki:, article:, user_id: 1,
               start:, end: timeslice_end, character_sum: 500, references_count: 3,
               revision_count: 3)
        create(:article_course_user_wiki_timeslice, course:, wiki:, article:, user_id: 2,
               start:, end: timeslice_end, character_sum: 200, references_count: 1,
               revision_count: 2)
      end

      it 'computes character_sum and references_count from ACUWT for student mainspace articles' do
        course_wiki_timeslice = described_class.find_by(course:, wiki:, start:)
        course_wiki_timeslice.update_cache_from_acuwt

        expect(course_wiki_timeslice.character_sum).to eq(700)
        expect(course_wiki_timeslice.references_count).to eq(4)
      end

      it 'computes revision_count from ACUWT across all tracked articles' do
        course_wiki_timeslice = described_class.find_by(course:, wiki:, start:)
        course_wiki_timeslice.update_cache_from_acuwt

        expect(course_wiki_timeslice.revision_count).to eq(5)
      end

      it 'computes mw_rev_count from ACUWT across all articles' do
        course_wiki_timeslice = described_class.find_by(course:, wiki:, start:)
        course_wiki_timeslice.update_cache_from_acuwt

        expect(course_wiki_timeslice.mw_rev_count).to eq(5)
      end

      context 'when a student also has ACUWT for a non-mainspace article' do
        let(:draft_article) { create(:article, namespace: Article::Namespaces::DRAFT) }

        before do
          create(:article_course_user_wiki_timeslice, course:, wiki:, article: draft_article,
                 user_id: 1, start:, end: timeslice_end, character_sum: 888, references_count: 10,
                 revision_count: 4)
        end

        it 'excludes non-mainspace articles from character_sum and references_count' do
          course_wiki_timeslice = described_class.find_by(course:, wiki:, start:)
          course_wiki_timeslice.update_cache_from_acuwt

          expect(course_wiki_timeslice.character_sum).to eq(700)
          expect(course_wiki_timeslice.references_count).to eq(4)
        end

        it 'includes non-mainspace articles in revision_count' do
          course_wiki_timeslice = described_class.find_by(course:, wiki:, start:)
          course_wiki_timeslice.update_cache_from_acuwt

          expect(course_wiki_timeslice.revision_count).to eq(9)
        end
      end

      context 'when the article is deleted' do
        before do
          article.update(deleted: true)
        end

        it 'excludes deleted articles from revision_count' do
          course_wiki_timeslice = described_class.find_by(course:, wiki:, start:)
          course_wiki_timeslice.update_cache_from_acuwt

          expect(course_wiki_timeslice.revision_count).to eq(0)
        end

        it 'excludes deleted articles from mw_rev_count' do
          course_wiki_timeslice = described_class.find_by(course:, wiki:, start:)
          course_wiki_timeslice.update_cache_from_acuwt

          expect(course_wiki_timeslice.mw_rev_count).to eq(0)
        end
      end

      context 'when the article course is not tracked' do
        before do
          ArticlesCourses.find(1).update(tracked: false)
        end

        it 'excludes non-tracked articles from character_sum and references_count' do
          course_wiki_timeslice = described_class.find_by(course:, wiki:, start:)
          course_wiki_timeslice.update_cache_from_acuwt

          expect(course_wiki_timeslice.character_sum).to eq(0)
          expect(course_wiki_timeslice.references_count).to eq(0)
        end

        it 'excludes non-tracked articles from revision_count' do
          course_wiki_timeslice = described_class.find_by(course:, wiki:, start:)
          course_wiki_timeslice.update_cache_from_acuwt

          expect(course_wiki_timeslice.revision_count).to eq(0)
        end

        it 'includes non-tracked articles in mw_rev_count' do
          course_wiki_timeslice = described_class.find_by(course:, wiki:, start:)
          course_wiki_timeslice.update_cache_from_acuwt

          expect(course_wiki_timeslice.mw_rev_count).to eq(5)
        end
      end

      # ArticlesCourses records are only created for the course's tracked namespaces,
      # so a missing record means the article is outside them.
      context 'when a mainspace article has no articles_courses record' do
        let(:untracked_ns_article) { create(:article, id: 20, namespace: 0) }

        before do
          create(:article_course_user_wiki_timeslice, course:, wiki:,
                 article: untracked_ns_article, user_id: 1, start:, end: timeslice_end,
                 character_sum: 4213, references_count: 7, revision_count: 3)
        end

        it 'excludes the article from character_sum and references_count' do
          course_wiki_timeslice = described_class.find_by(course:, wiki:, start:)
          course_wiki_timeslice.update_cache_from_acuwt

          expect(course_wiki_timeslice.character_sum).to eq(700)
          expect(course_wiki_timeslice.references_count).to eq(4)
        end
      end

      context 'when an instructor has ACUWT records' do
        before do
          create(:user, id: 3, username: 'InstructorUser')
          create(:courses_user, course:, user_id: 3, role: CoursesUsers::Roles::INSTRUCTOR_ROLE)
          create(:article_course_user_wiki_timeslice, course:, wiki:, article:, user_id: 3,
                 start:, end: timeslice_end, character_sum: 999, references_count: 10,
                 revision_count: 4)
        end

        it 'includes instructor revisions in revision_count but not character_sum' do
          course_wiki_timeslice = described_class.find_by(course:, wiki:, start:)
          course_wiki_timeslice.update_cache_from_acuwt

          expect(course_wiki_timeslice.revision_count).to eq(9)
          expect(course_wiki_timeslice.character_sum).to eq(700)
        end
      end

      context 'when course is article-scoped' do
        let(:unscoped_article) { create(:article, id: 10, namespace: 0) }

        before do
          course.add_flag(key: :article_scoped)
          create(:assignment, course_id: course.id, article_id: article.id,
                 article_title: article.title, wiki_id: wiki.id)
          create(:articles_course, article: unscoped_article, course:)
          create(:article_course_user_wiki_timeslice, course:, wiki:, article: unscoped_article,
                 user_id: 1, start:, end: timeslice_end, revision_count: 7,
                 character_sum: 999, references_count: 50)
        end

        it 'excludes out-of-scope articles from revision_count' do
          course_wiki_timeslice = described_class.find_by(course:, wiki:, start:)
          course_wiki_timeslice.update_cache_from_acuwt

          # Only scoped article ACUWT: 3 + 2 = 5; unscoped article (7) is excluded
          expect(course_wiki_timeslice.revision_count).to eq(5)
        end

        it 'excludes out-of-scope articles from mw_rev_count' do
          course_wiki_timeslice = described_class.find_by(course:, wiki:, start:)
          course_wiki_timeslice.update_cache_from_acuwt

          # Only scoped article ACUWT: 3 + 2 = 5; unscoped article (7) is excluded
          expect(course_wiki_timeslice.mw_rev_count).to eq(5)
        end

        it 'excludes out-of-scope articles from character_sum' do
          course_wiki_timeslice = described_class.find_by(course:, wiki:, start:)
          course_wiki_timeslice.update_cache_from_acuwt

          # Only scoped article ACUWT: 500 + 200 = 700; unscoped (999) is excluded
          expect(course_wiki_timeslice.character_sum).to eq(700)
        end

        it 'excludes out-of-scope articles from references_count' do
          course_wiki_timeslice = described_class.find_by(course:, wiki:, start:)
          course_wiki_timeslice.update_cache_from_acuwt

          # Only scoped article ACUWT: 3 + 1 = 4; unscoped (50) is excluded
          expect(course_wiki_timeslice.references_count).to eq(4)
        end
      end

      context 'when wiki is wikidata' do
        let(:wikidata_wiki) { Wiki.get_or_create(language: nil, project: 'wikidata') }

        before do
          stub_wiki_validation
          TimesliceManager.new(course)
                         .create_timeslices_for_new_course_wiki_records([wikidata_wiki])
          create(:article_course_user_wiki_timeslice, course:, wiki: wikidata_wiki, article:,
                 user_id: 1, start:, end: timeslice_end,
                 stats: { 'claims created' => 3, 'labels added' => 2, 'total revisions' => 5 })
          create(:article_course_user_wiki_timeslice, course:, wiki: wikidata_wiki, article:,
                 user_id: 2, start:, end: timeslice_end,
                 stats: { 'claims created' => 1, 'total revisions' => 2 })
        end

        it 'aggregates wikidata stats from ACUWT records' do
          cuwt = described_class.find_by(course:, wiki: wikidata_wiki, start:)
          cuwt.update_cache_from_acuwt

          expect(cuwt.stats['claims created']).to eq(4)
          expect(cuwt.stats['labels added']).to eq(2)
          expect(cuwt.stats['total revisions']).to eq(7)
        end

        it 'omits stats keys with no ACUWT contributions' do
          cuwt = described_class.find_by(course:, wiki: wikidata_wiki, start:)
          cuwt.update_cache_from_acuwt

          expect(cuwt.stats).not_to have_key('descriptions added')
        end

        context 'when course is article-scoped' do
          let(:unscoped_article) { create(:article, id: 10, namespace: 0) }

          before do
            course.add_flag(key: :article_scoped)
            create(:assignment, course_id: course.id, article_id: article.id,
                   article_title: article.title, wiki_id: wikidata_wiki.id)
            create(:articles_course, article: unscoped_article, course:)
            create(:article_course_user_wiki_timeslice, course:, wiki: wikidata_wiki,
                   article: unscoped_article, user_id: 1, start:, end: timeslice_end,
                   stats: { 'claims created' => 99, 'total revisions' => 50 })
          end

          it 'excludes out-of-scope articles from wikidata stats' do
            cuwt = described_class.find_by(course:, wiki: wikidata_wiki, start:)
            cuwt.update_cache_from_acuwt

            # Only scoped article ACUWT: claims created 3+1=4; unscoped (99) excluded
            expect(cuwt.stats['claims created']).to eq(4)
            expect(cuwt.stats['total revisions']).to eq(7)
          end
        end

        context 'when an article is deleted' do
          let(:deleted_article) { create(:article, title: 'Deleted item', deleted: true) }

          before do
            create(:article_course_user_wiki_timeslice, course:, wiki: wikidata_wiki,
                   article: deleted_article, user_id: 1, start:, end: timeslice_end,
                   stats: { 'claims created' => 50, 'total revisions' => 20 })
          end

          it 'excludes deleted articles from wikidata stats' do
            cuwt = described_class.find_by(course:, wiki: wikidata_wiki, start:)
            cuwt.update_cache_from_acuwt

            expect(cuwt.stats['claims created']).to eq(4)
            expect(cuwt.stats['total revisions']).to eq(7)
          end
        end
      end

      it 'always clears needs_update on the CWT' do
        cwt = described_class.find_by(course:, wiki:, start:)
        cwt.update(needs_update: true)
        cwt.update_cache_from_acuwt
        expect(cwt.needs_update).to eq(false)
      end
    end
  end
end
