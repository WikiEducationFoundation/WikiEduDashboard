# frozen_string_literal: true
# == Schema Information
#
# Table name: courses
#
#  id                    :integer          not null, primary key
#  title                 :string(255)
#  created_at            :datetime
#  updated_at            :datetime
#  start                 :datetime
#  end                   :datetime
#  school                :string(255)
#  term                  :string(255)
#  character_sum         :integer          default(0)
#  view_sum              :bigint           default(0)
#  user_count            :integer          default(0)
#  article_count         :integer          default(0)
#  revision_count        :integer          default(0)
#  slug                  :string(255)
#  subject               :string(255)
#  expected_students     :integer
#  description           :text(65535)
#  submitted             :boolean          default(FALSE)
#  passcode              :string(255)
#  timeline_start        :datetime
#  timeline_end          :datetime
#  day_exceptions        :string(2000)     default("")
#  weekdays              :string(255)      default("0000000")
#  new_article_count     :integer          default(0)
#  no_day_exceptions     :boolean          default(FALSE)
#  trained_count         :integer          default(0)
#  cloned_status         :integer
#  type                  :string(255)      default("ClassroomProgramCourse")
#  upload_count          :integer          default(0)
#  uploads_in_use_count  :integer          default(0)
#  upload_usages_count   :integer          default(0)
#  syllabus_file_name    :string(255)
#  syllabus_content_type :string(255)
#  syllabus_file_size    :bigint
#  syllabus_updated_at   :datetime
#  home_wiki_id          :integer
#  recent_revision_count :integer          default(0)
#  needs_update          :boolean          default(FALSE)
#  chatroom_id           :string(255)
#  flags                 :text(65535)
#  level                 :string(255)
#  private               :boolean          default(FALSE)
#  withdrawn             :boolean          default(FALSE)
#  references_count      :integer          default(0)
#

require 'rails_helper'
require "#{Rails.root}/lib/replica"

describe VisitingScholarship, type: :model do
  describe 'update caches' do
    before do
      create(:courses_user,
             user_id: scholar.id,
             course_id: vs.id,
             role: CoursesUsers::Roles::STUDENT_ROLE)
      create(:assignment, user_id: scholar.id, course_id: vs.id,
                          article_id: assigned_article.id, article_title: 'Assigned')

      allow(Replica).to receive(:new).and_return(replica_instance)
      allow(replica_instance).to receive(:get_revisions).and_return(revisions)
      VCR.use_cassette 'visiting_scholarship_update' do
        UpdateCourseStats.new(vs)
      end
    end

    let(:vs) do
      create(:visiting_scholarship,
             start: 2.days.ago,
             end: Time.zone.today + 2.days,
             flags: { use_acuwt: true })
    end
    let(:scholar) { create(:user) }
    let(:random_article) { create(:article, title: 'Random', namespace: 0) }
    let(:assigned_article) { create(:article, title: 'Assigned', namespace: 0) }
    let(:replica_instance) { instance_double(Replica) }
    let(:chars) { 1234 }
    let(:revisions) do
      [
        [
          random_article.mw_page_id.to_s,
          {
            'article' => {
              'mw_page_id' => random_article.mw_page_id.to_s,
              'title' => random_article.title,
              'namespace' => '0',
              'wiki_id' => 1
            },
            'revisions' => [
              { 'mw_rev_id' => '849116430', 'date' => 1.day.ago.strftime('%Y%m%d'),
                'characters' => '569', 'mw_page_id' => random_article.mw_page_id.to_s,
                'username' => scholar.username, 'new_article' => 'false',
                'system' => 'false', 'wiki_id' => 1 }
            ]
          }
        ],
        [
          assigned_article.mw_page_id.to_s,
          {
            'article' => {
              'mw_page_id' => assigned_article.mw_page_id.to_s,
              'title' => assigned_article.title,
              'namespace' => '0',
              'wiki_id' => 1
            },
            'revisions' => [
              { 'mw_rev_id' => '849116431', 'date' => 1.day.ago.strftime('%Y%m%d'),
                'characters' => chars, 'mw_page_id' => assigned_article.mw_page_id.to_s,
                'username' => scholar.username, 'new_article' => 'false',
                'system' => 'false', 'wiki_id' => 1 }
            ]
          }
        ]
      ]
    end

    it 'onlies count assigned articles' do
      expect(vs.article_count).to eq(1)
    end

    it 'onlies generate ArticlesCourses for assigned articles' do
      expect(vs.articles_courses.count).to eq(1)
    end

    it 'onlies count revisions to assigned articles' do
      expect(vs.revision_count).to eq(1)
    end

    it 'onlies count characters for assigned articles' do
      expect(vs.character_sum).to eq(chars)
    end
  end

  describe '#scoped_article?' do
    before do
      create(:article, title: 'Category_article')
      unassigned_article
      create(:assignment, course:, article:, article_title: article.title, wiki:)
      create(:categories_courses, course:, category:)
    end

    let(:wiki) { Wiki.get_or_create(language: 'en', project: 'wikipedia') }
    let(:course) { create(:visiting_scholarship, start: '2018-01-01', end: '2018-12-31') }
    let(:category) { create(:category, wiki:, article_titles: ['Category_article']) }
    let(:article) { create(:article, title: 'Assigned_article') }
    let(:unassigned_article) { create(:article, title: 'Unassigned_article') }
    # scoped_article? only checks the mw_page_id against the assigned articles, so any
    # sum of two ids is high enough to be absent from that list.
    let(:unused_mw_page_id) { article.mw_page_id + unassigned_article.mw_page_id }

    it 'does not consider articles in categories as scoped articles' do
      expect(course.scoped_article?(wiki, 'Category_article', unused_mw_page_id)).to eq(false)
    end

    it 'considers assigned articles as scoped articles even though the title changed' do
      expect(course.scoped_article?(wiki, 'assigned article', article.mw_page_id)).to eq(true)
    end

    it 'considers assigned articles as scoped articles based on title' do
      expect(course.scoped_article?(wiki, 'Assigned_article', unused_mw_page_id)).to eq(true)
    end

    it 'returns false for unassigned articles' do
      expect(course.scoped_article?(wiki, 'Unassigned_article', unassigned_article.mw_page_id))
        .to eq(false)
    end
  end
end
