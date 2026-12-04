# frozen_string_literal: true
# == Schema Information
#
# Table name: article_course_timeslices
#
#  id               :bigint           not null, primary key
#  course_id        :integer          not null
#  article_id       :integer          not null
#  start            :datetime
#  end              :datetime
#  character_sum    :integer          default(0)
#  references_count :integer          default(0)
#  revision_count   :integer          default(0)
#  user_ids         :text(65535)
#  new_article      :boolean          default(FALSE)
#  tracked          :boolean          default(TRUE)
#  created_at       :datetime         not null
#  updated_at       :datetime         not null
#  first_revision   :datetime
#
class ArticleCourseTimeslice < ApplicationRecord
  belongs_to :article
  belongs_to :course

  scope :non_empty, -> { where.not(user_ids: nil) }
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

  # Bulk-update ACT rows for a single timeslice window from stored ACUWT records.
  # Replaces the per-article find_or_create_by + N aggregate queries with one SELECT
  # (all ACUWT for the window) + one upsert_all.
  def self.bulk_update_from_acuwt(course, wiki, ts_start, ts_end)
    records = act_records_from_acuwt(course, wiki, ts_start, ts_end)
    return if records.empty?
    upsert_all(records,
               update_only: %i[revision_count character_sum references_count
                               user_ids new_article first_revision updated_at])
  end

  ####################
  # Instance methods #
  ####################

  # The totals of a timeslice belong to every user in user_ids.
  def edited_by?(user_id)
    user_ids.include?(user_id)
  end

  # Takes an array of revisions for the article_course_timeslice
  def update_cache_from_revisions(revisions)
    # Filter the deleted revisions
    live_revisions = revisions.reject { |r| r.deleted || r.system }
    self.revision_count = live_revisions.size
    self.character_sum = live_revisions.sum { |r| r.characters.to_i.positive? ? r.characters : 0 }
    self.references_count = live_revisions.sum(&:references_added)
    self.user_ids = associated_user_ids(live_revisions)
    self.new_article = revisions.any?(&:new_article)
    # first_revision may be nil if revision count is 0
    self.first_revision = live_revisions.minimum(:date)
    save
  end

  def self.act_records_from_acuwt(course, wiki, ts_start, ts_end)
    now = Time.current
    base = { course_id: course.id, start: ts_start, end: ts_end }
    ArticleCourseUserWikiTimeslice
      .where(course:, wiki:, start: ts_start, end: ts_end)
      .group_by(&:article_id)
      .map do |article_id, rows|
        { **base, article_id:, created_at: now, updated_at: now,
          **act_stats_from_acuwt(rows) }
      end
  end
  private_class_method :act_records_from_acuwt

  def self.act_stats_from_acuwt(rows)
    { revision_count: rows.sum(&:revision_count),
      character_sum: rows.sum(&:character_sum),
      references_count: rows.sum(&:references_count),
      user_ids: rows.select { |r| r.revision_count.positive? }.map(&:user_id),
      new_article: rows.any?(&:new_article),
      first_revision: rows.map(&:first_revision).compact.min }
  end
  private_class_method :act_stats_from_acuwt

  private

  def associated_user_ids(revisions)
    return [] if revisions.blank?
    revisions.filter_map(&:user_id).uniq
  end
end
