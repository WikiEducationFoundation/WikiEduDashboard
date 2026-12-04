# frozen_string_literal: true

#= Finds courses that are due for data updates but haven't finished one
# recently. CourseDataUpdateWorker rescues its own errors (reporting them to
# Sentry), so a failing course update never reaches Sidekiq; an update that
# doesn't finish shows up only as a course whose last finished update is old.
#
# Uses the update logs that UpdateLogger keeps in each course's flags.
class AssessCourseUpdateHealth
  OVERDUE_AFTER = 1.day
  MAX_LISTED = 50

  OverdueCourse = Struct.new(:course, :last_update, keyword_init: true)

  attr_reader :checked_count, :overdue

  def initialize(now: Time.current)
    @cutoff = now - OVERDUE_AFTER
    @overdue = []
    perform
  end

  def problem?
    @overdue.any?
  end

  def overdue_count
    @overdue.count
  end

  # When the longest-overdue course last finished an update, or nil if it never has.
  def overdue_since
    @overdue.first&.last_update
  end

  # The most overdue courses first; courses that have never finished an update lead.
  def listed
    @overdue.first(MAX_LISTED)
  end

  private

  def perform
    courses = Course.ready_for_update.reject(&:very_long_update?)
    @checked_count = courses.count
    courses.each do |course|
      last_update = last_finished_update(course)
      next unless overdue?(course, last_update)
      @overdue << OverdueCourse.new(course:, last_update:)
    end
    @overdue.sort_by! { |overdue| overdue.last_update || Time.zone.at(0) }
  end

  def overdue?(course, last_update)
    return last_update < @cutoff if last_update
    # Never finished an update: overdue only once its first update has had a
    # day to run, so a course that just became ready isn't counted.
    first_enqueued = first_update_enqueued_at(course)
    first_enqueued.present? && first_enqueued < @cutoff
  end

  def last_finished_update(course)
    logs = course.flags['update_logs']
    return if logs.blank?
    logs[logs.keys.max]&.dig('end_time')&.to_time
  end

  def first_update_enqueued_at(course)
    first_update = course.flags[:first_update] || course.flags['first_update']
    return if first_update.blank?
    (first_update[:enqueued_at] || first_update['enqueued_at'])&.to_time
  end
end
