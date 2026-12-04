# frozen_string_literal: true

require_dependency "#{Rails.root}/lib/process_health_registry"
require_dependency "#{Rails.root}/app/services/assess_course_update_health"

#= Works out the status of each process in ProcessHealthRegistry (enabled on
# this Dashboard) from its ProcessHealthCheck record, plus the health of
# course updates, for the admin process health page.
class AssessProcessHealth
  # status is one of STATUSES. A process with no record yet (it hasn't run since
  # tracking began) is :no_record, which is not counted as a problem.
  Row = Struct.new(:entry, :record, :status, keyword_init: true) do
    def problem?
      PROBLEM_STATUSES.include?(status)
    end
  end

  STATUSES = %i[failing skipped stale ok no_record].freeze
  PROBLEM_STATUSES = %i[failing skipped stale].freeze

  attr_reader :rows, :course_updates

  def initialize(now: Time.current)
    @now = now
    @rows = []
    perform
  end

  def rows_by_group
    rows.group_by { |row| row.entry.group }
  end

  def problem_rows
    rows.select(&:problem?)
  end

  # Number of processes that need attention, counting overdue course updates as one.
  def problem_count
    problem_rows.count + (course_updates.problem? ? 1 : 0)
  end

  private

  def perform
    entries = ProcessHealthRegistry.enabled
    records = ProcessHealthCheck.where(key: entries.map(&:key)).index_by(&:key)
    @rows = entries.map do |entry|
      record = records[entry.key]
      Row.new(entry:, record:, status: status_for(entry, record))
    end
    @course_updates = AssessCourseUpdateHealth.new(now: @now)
  end

  def status_for(entry, record)
    return :no_record if record.nil?
    return :failing if record.failing?
    return :skipped if record.skipped?
    return :stale if stale?(entry, record)
    :ok
  end

  def stale?(entry, record)
    record.last_succeeded_at.nil? || record.last_succeeded_at < @now - entry.stale_after
  end
end
