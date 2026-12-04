# frozen_string_literal: true
# == Schema Information
#
# Table name: course_user_wiki_timeslices
#
#  id                  :bigint           not null, primary key
#  course_id           :integer          not null
#  user_id             :integer          not null
#  wiki_id             :integer          not null
#  start               :datetime
#  end                 :datetime
#  character_sum_ms    :integer          default(0)
#  character_sum_us    :integer          default(0)
#  character_sum_draft :integer          default(0)
#  references_count    :integer          default(0)
#  revision_count      :integer          default(0)
#  created_at          :datetime         not null
#  updated_at          :datetime         not null
#

require 'rails_helper'
require "#{Rails.root}/lib/timeslice_manager"

describe CourseUserWikiTimeslice, type: :model do
  before { stub_const('TimesliceManager::TIMESLICE_DURATION', 86400) }

  let(:wiki) { Wiki.get_or_create(language: 'en', project: 'wikipedia') }
  let(:user) { create(:user, username: 'User') }
  let(:start) { '2015-01-01'.to_date }
  let(:course) { create(:course, start:, end: '2015-07-01'.to_date) }
  let(:article) { create(:article, title: 'Selfie') }
  let(:sandbox) { create(:article, title: 'User/Selfie', namespace: Article::Namespaces::USER) }
  let(:draft) { create(:article, title: 'Selfie', namespace: Article::Namespaces::DRAFT) }
  let(:courses_user) do
    create(:courses_user,
           course:,
           user:)
  end

  describe '.update_from_acuwt' do
    before do
      create(:articles_course, article:, course:)
      create(:articles_course, article: sandbox, course:)
      create(:article_course_user_wiki_timeslice, course:, article:, wiki:, user:,
             start:, end: start + 1.day, revision_count: 2, character_sum: 100,
             references_count: 3)
      create(:article_course_user_wiki_timeslice, course:, article: sandbox, wiki:, user:,
             start:, end: start + 1.day, revision_count: 1, character_sum: 50,
             references_count: 0)
    end

    it 'creates a course user wiki timeslice aggregated from ACUWT' do
      expect(described_class.find_by(course:, wiki:, user:, start:)).to be_nil
      described_class.update_from_acuwt(course, [user.id], wiki, start, start + 1.day)
      cuwt = described_class.find_by(course:, wiki:, user:, start:)
      expect(cuwt.revision_count).to eq(3)
      expect(cuwt.character_sum_ms).to eq(100)
      expect(cuwt.character_sum_us).to eq(50)
      expect(cuwt.references_count).to eq(3)
    end

    it 'updates an existing course user wiki timeslice' do
      create(:course_user_wiki_timeslice, course:, user:, wiki:, start:, end: start + 1.day)
      described_class.update_from_acuwt(course, [user.id], wiki, start, start + 1.day)
      expect(described_class.where(course:, user:, wiki:).count).to eq(1)
      expect(described_class.find_by(course:, user:, wiki:, start:).revision_count).to eq(3)
    end

    context 'with several users' do
      let(:second_user) { create(:user, username: 'Second') }
      let(:third_user) { create(:user, username: 'Third') }
      let(:user_ids) { [user.id, second_user.id, third_user.id] }

      before do
        create(:article_course_user_wiki_timeslice, course:, article:, wiki:, user: second_user,
               start:, end: start + 1.day, revision_count: 4, character_sum: 20)
        create(:course_user_wiki_timeslice, course:, user: third_user, wiki:, start:,
               end: start + 1.day, revision_count: 7)
      end

      def queries_matching(pattern)
        statements = []
        callback = ->(event) { statements << event.payload[:sql] }
        ActiveSupport::Notifications.subscribed(callback, 'sql.active_record') do
          described_class.update_from_acuwt(course, user_ids, wiki, start, start + 1.day)
        end
        statements.grep(pattern).count
      end

      it 'updates a timeslice for each user' do
        described_class.update_from_acuwt(course, user_ids, wiki, start, start + 1.day)
        expect(described_class.find_by(user:, start:).revision_count).to eq(3)
        expect(described_class.find_by(user: second_user, start:).revision_count).to eq(4)
        # third_user has no ACUWT records, so the existing timeslice is reset
        expect(described_class.find_by(user: third_user, start:).revision_count).to eq(0)
      end

      it 'loads ACUWT records and existing timeslices once, not once per user' do
        expect(queries_matching(/SELECT .* FROM `article_course_user_wiki_timeslices`/))
          .to eq(1)
        expect(queries_matching(/SELECT .* FROM `course_user_wiki_timeslices`/)).to eq(1)
        expect(queries_matching(/FROM `articles_courses`.*`tracked`/)).to eq(1)
      end
    end

    context 'when course is article-scoped' do
      let(:unscoped_article) { create(:article, title: 'Unscoped') }

      before do
        course.add_flag(key: :article_scoped)
        create(:assignment, course_id: course.id, article_id: article.id,
               article_title: article.title, wiki_id: wiki.id)
        create(:articles_course, article: unscoped_article, course:)
        create(:article_course_user_wiki_timeslice, course:, article: unscoped_article, wiki:,
               user:, start:, end: start + 1.day, revision_count: 5,
               character_sum: 999, references_count: 50)
      end

      it 'excludes out-of-scope articles' do
        described_class.update_from_acuwt(course, [user.id], wiki, start, start + 1.day)
        cuwt = described_class.find_by(course:, wiki:, user:, start:)
        # Only `article` (mainspace) is in scoped_article_ids.
        # `sandbox` (userspace, no assignment) and `unscoped_article` are excluded.
        expect(cuwt.revision_count).to eq(2)
        expect(cuwt.character_sum_ms).to eq(100)
        expect(cuwt.references_count).to eq(3)
      end
    end
  end

  describe '#update_cache_from_acuwt' do
    let(:cu_timeslice) do
      create(:course_user_wiki_timeslice, course:, user:, wiki:, start:, end: start + 1.day)
    end

    before do
      create(:articles_course, article:, course:)
      create(:articles_course, article: sandbox, course:)
      create(:articles_course, article: draft, course:)
      create(:article_course_user_wiki_timeslice, course:, article:, wiki:, user:,
             start:, end: start + 1.day, revision_count: 2, character_sum: 100, references_count: 3)
      create(:article_course_user_wiki_timeslice, course:, article: sandbox, wiki:, user:,
             start:, end: start + 1.day, revision_count: 1, character_sum: 50, references_count: 0)
      create(:article_course_user_wiki_timeslice, course:, article: draft, wiki:, user:,
             start:, end: start + 1.day, revision_count: 3, character_sum: 225, references_count: 0)
    end

    let(:acuwt_records) do
      ArticleCourseUserWikiTimeslice.where(course:, user:, wiki:, start:, end: start + 1.day)
    end
    let(:excluded_article_ids) { course.articles_courses.not_tracked.pluck(:article_id) }

    it 'updates cache correctly respecting namespaces' do
      cu_timeslice.update_cache_from_acuwt(acuwt_records, excluded_article_ids)
      expect(cu_timeslice.character_sum_ms).to eq(100)
      expect(cu_timeslice.character_sum_us).to eq(50)
      expect(cu_timeslice.character_sum_draft).to eq(225)
      expect(cu_timeslice.references_count).to eq(3)
      expect(cu_timeslice.revision_count).to eq(6)
    end

    it 'excludes revisions for not-tracked articles' do
      ArticlesCourses.find_by(article:, course:).update(tracked: false)
      cu_timeslice.update_cache_from_acuwt(acuwt_records, excluded_article_ids)
      expect(cu_timeslice.character_sum_ms).to eq(0)
      expect(cu_timeslice.character_sum_us).to eq(50)
      expect(cu_timeslice.character_sum_draft).to eq(225)
      expect(cu_timeslice.references_count).to eq(0)
      expect(cu_timeslice.revision_count).to eq(4)
    end

    # ArticlesCourses records are only created for the course's tracked namespaces,
    # so a missing record means the article is outside them.
    context 'when an article has no articles_courses record' do
      let(:untracked_ns_article) { create(:article, title: 'Sourdough') }
      let(:untracked_ns_draft) do
        create(:article, title: 'Sourdough', namespace: Article::Namespaces::DRAFT)
      end

      before do
        create(:article_course_user_wiki_timeslice, course:, article: untracked_ns_article,
               wiki:, user:, start:, end: start + 1.day, revision_count: 3,
               character_sum: 4213, references_count: 7)
        create(:article_course_user_wiki_timeslice, course:, article: untracked_ns_draft,
               wiki:, user:, start:, end: start + 1.day, revision_count: 2,
               character_sum: 812, references_count: 0)
      end

      it 'excludes mainspace articles from character_sum_ms and references_count' do
        cu_timeslice.update_cache_from_acuwt(acuwt_records, excluded_article_ids)
        expect(cu_timeslice.character_sum_ms).to eq(100)
        expect(cu_timeslice.references_count).to eq(3)
      end

      # Matches the legacy path, which doesn't filter draft characters by namespace.
      it 'still includes draft articles in character_sum_draft' do
        cu_timeslice.update_cache_from_acuwt(acuwt_records, excluded_article_ids)
        expect(cu_timeslice.character_sum_draft).to eq(225 + 812)
      end
    end
  end
end
