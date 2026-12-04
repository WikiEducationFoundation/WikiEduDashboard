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
class CourseUserWikiTimeslice < ApplicationRecord
  belongs_to :course
  belongs_to :user
  belongs_to :wiki
  scope :for_course_user_and_wiki, ->(course, user, wiki) { where(course:, user:, wiki:) }
  # Returns the timeslice to which a datetime belongs (it should be a single timeslice)
  scope :for_datetime, ->(datetime) { where('start <= ? AND end > ?', datetime, datetime) }
  # Returns all the timeslices in a given period
  scope :in_period, lambda { |period_start, period_end|
                      where('start >= ? AND end <= ?', period_start, period_end)
                    }
  scope :for_revisions_between, lambda { |period_start, period_end|
    in_period(period_start, period_end).or(for_datetime(period_start)).or(for_datetime(period_end))
  }

  serialize :user_ids, type: Array # This text field only stores user ids as text

  #################
  # Class methods #
  #################

  # Loads the ACUWT records and existing timeslices for all users at once,
  # rather than querying per user.
  def self.update_from_acuwt(course, user_ids, wiki, start, finish)
    return if user_ids.empty?
    acuwt_records = ArticleCourseUserWikiTimeslice
                      .where(course:, user_id: user_ids, wiki:, start:, end: finish)
    acuwt_records = acuwt_records.where(article_id: course.scoped_article_ids) if
      course.only_scoped_articles_course?
    records_by_user = acuwt_records.group_by(&:user_id)
    timeslices_by_user = where(course:, user_id: user_ids, wiki:, start:, end: finish)
                         .index_by(&:user_id)
    excluded_article_ids = course.articles_courses.not_tracked.pluck(:article_id)
    user_ids.each do |user_id|
      cu_timeslice = timeslices_by_user[user_id] ||
                     create(course:, user_id:, wiki:, start:, end: finish)
      cu_timeslice.update_cache_from_acuwt(records_by_user[user_id] || [], excluded_article_ids)
    end
  end

  ####################
  # Instance methods #
  ####################

  def update_cache_from_acuwt(acuwt_records, excluded_article_ids)
    records = acuwt_records.to_a
    tracked_records = records.reject { |r| excluded_article_ids.include?(r.article_id) }
    by_ns = records_by_namespace(tracked_records)
    update_character_sum_from_acuwt(by_ns, mainspace_records_in_tracked_namespaces(by_ns))
    self.revision_count = filtered_live_acuwt_records(tracked_records).sum(&:revision_count)
    save
  end

  private

  def filtered_live_acuwt_records(records)
    article_ids = records.map(&:article_id)
    live_article_ids = Article.where(id: article_ids, deleted: false).pluck(:id)
    records.select { |r| live_article_ids.include?(r.article_id) }
  end

  def records_by_namespace(records)
    article_ids = records.map(&:article_id)
    articles_by_id = Article.where(id: article_ids, deleted: false).index_by(&:id)
    records.group_by { |r| articles_by_id[r.article_id]&.namespace }
  end

  # Mainspace records for articles that have an articles_courses record (AC records
  # only exist for the course's tracked namespaces).
  def mainspace_records_in_tracked_namespaces(by_ns)
    ms_records = by_ns[Article::Namespaces::MAINSPACE] || []
    return ms_records if ms_records.empty?
    tracked_article_ids = course.articles_courses
                                .where(article_id: ms_records.map(&:article_id))
                                .pluck(:article_id).to_set
    ms_records.select { |r| tracked_article_ids.include?(r.article_id) }
  end

  def update_character_sum_from_acuwt(by_ns, ms_records)
    us_records = by_ns[Article::Namespaces::USER] || []
    draft_records = by_ns[Article::Namespaces::DRAFT] || []
    self.character_sum_ms = ms_records.sum(&:character_sum)
    self.character_sum_us = us_records.sum(&:character_sum)
    self.character_sum_draft = draft_records.sum(&:character_sum)
    self.references_count = ms_records.sum(&:references_count)
  end
end
