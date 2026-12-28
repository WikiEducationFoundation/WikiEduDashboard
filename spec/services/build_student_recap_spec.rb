# frozen_string_literal: true

require 'rails_helper'

describe BuildStudentRecap do
  let(:wiki) { Wiki.get_or_create(language: 'en', project: 'wikipedia') }
  let(:course) do
    create(:course, start: 4.months.ago, end: 2.weeks.ago, home_wiki: wiki,
                    slug: 'State_U/Botany_Fall_(2026)', title: 'Botany Fall 2026')
  end
  let(:student) do
    create(:user, username: 'StudentEditor', email: 'student@example.edu', real_name: 'Alex Rivera')
  end
  let(:live_article) do
    create(:article, title: 'Photosynthesis', wiki:, mw_page_id: 25_001, deleted: false)
  end
  let!(:enrollment) do
    create(:courses_user, course:, user: student, role: CoursesUsers::Roles::STUDENT_ROLE,
                          character_sum_ms: 2500, references_count: 6, revision_count: 11)
  end
  let!(:articles_course) do
    create(:articles_course, course:, article: live_article, user_ids: [student.id],
                             new_article: true, tracked: true, view_count: 1850)
  end

  describe '#eligible? and #recap' do
    it 'marks a qualifying student in a completed public course as eligible with snapshot data' do
      result = described_class.new(course:, user: student)

      expect(result).to be_eligible
      expect(result.ineligibility_reasons).to be_empty
      expect(result.recap[:student][:greeting_name]).to eq('Alex Rivera')
      expect(result.recap[:metrics]).to include(
        words_added: WordCount.from_characters(2500),
        references_added: 6,
        revisions_count: 11,
        live_article_count: 1,
        new_article_count: 1,
        total_course_period_views: 1850,
        deleted_article_count: 0
      )
      expect(result.recap[:articles]).to contain_exactly(
        include(
          title: 'Photosynthesis',
          permalink_url: 'https://en.wikipedia.org/wiki/?curid=25001',
          new_article: true,
          course_period_views: 1850
        )
      )
      expect(result.recap[:context][:enrolled_in_later_course]).to be(false)
    end

    it 'marks students in private courses as ineligible' do
      course.update!(private: true)
      result = described_class.new(course:, user: student)

      expect(result).not_to be_eligible
      expect(result.ineligibility_reasons).to include(:private_course)
    end

    it 'marks students in withdrawn or ongoing courses as ineligible' do
      course.update!(withdrawn: true, end: 1.week.from_now)
      result = described_class.new(course:, user: student)

      expect(result).not_to be_eligible
      expect(result.ineligibility_reasons).to include(:withdrawn_course, :course_not_ended)
    end

    it 'marks students below the word cutoff or without email as ineligible' do
      student.update!(email: nil)
      enrollment.update!(character_sum_ms: 400)
      result = described_class.new(course:, user: student)

      expect(result).not_to be_eligible
      expect(result.ineligibility_reasons).to include(:missing_email, :below_word_threshold)
    end

    it 'excludes deleted and untracked articles from the live showcase list' do
      deleted_article = create(:article, title: 'Removed_Draft', wiki:, mw_page_id: 25_002,
                                         deleted: true)
      untracked_article = create(:article, title: 'Talk_Page_Work', wiki:, mw_page_id: 25_003,
                                           deleted: false)
      create(:articles_course, course:, article: deleted_article, user_ids: [student.id],
                               tracked: true)
      create(:articles_course, course:, article: untracked_article, user_ids: [student.id],
                               tracked: false)

      result = described_class.new(course:, user: student)

      expect(result.recap[:articles].pluck(:title)).to eq(['Photosynthesis'])
      expect(result.recap[:metrics][:deleted_article_count]).to eq(1)
    end

    it 'marks student ineligible when only deleted articles remain' do
      live_article.update!(deleted: true)
      result = described_class.new(course:, user: student)

      expect(result).not_to be_eligible
      expect(result.ineligibility_reasons).to include(:no_live_articles)
    end

    it 'flags enrollment in another course ending after the recap course' do
      later_course = create(:course, slug: 'State_U/Followup_(2027)', start: 1.week.ago,
                                     end: 2.months.from_now)
      create(:courses_user, course: later_course, user: student,
                            role: CoursesUsers::Roles::STUDENT_ROLE)

      result = described_class.new(course:, user: student)

      expect(result.recap[:context][:enrolled_in_later_course]).to be(true)
    end
  end
end
