# frozen_string_literal: true

# == Schema Information
#
# Table name: process_health_checks
#
#  id                   :bigint           not null, primary key
#  key                  :string(255)      not null
#  last_outcome         :string(255)
#  last_run_at          :datetime
#  last_succeeded_at    :datetime
#  last_failed_at       :datetime
#  failing_since        :datetime
#  consecutive_failures :integer          default(0), not null
#  last_error           :text(65535)
#  created_at           :datetime         not null
#  updated_at           :datetime         not null
#

#= How the most recent run of one background process ended, and since when it
# has been failing. Processes are identified by a string key (usually a class
# name) listed in ProcessHealthRegistry.
#
# Recording is best-effort: a failure to write a health record is reported to
# Sentry but never raised, so health tracking can't break the process it tracks.
class ProcessHealthCheck < ApplicationRecord
  module Outcomes
    SUCCEEDED = 'succeeded'
    FAILED = 'failed'
    # Not run because an earlier step of the same update failed.
    SKIPPED = 'skipped'
  end

  MAX_ERROR_LENGTH = 2000

  # Runs the block, records whether it raised, and re-raises if it did.
  # Only StandardError counts as a failure: Sidekiq::Shutdown and other
  # Interrupts mean the process was stopped, not that it is broken.
  def self.track(key)
    result = yield
    record_success(key)
    result
  rescue StandardError => e
    record_failure(key, e)
    raise e
  end

  def self.record_success(key)
    now = Time.current
    write(key, last_outcome: Outcomes::SUCCEEDED, last_run_at: now, last_succeeded_at: now,
               failing_since: nil, consecutive_failures: 0)
  end

  def self.record_failure(key, error)
    now = Time.current
    write(key, last_outcome: Outcomes::FAILED, last_run_at: now, last_failed_at: now,
               last_error: "#{error.class}: #{error.message}".truncate(MAX_ERROR_LENGTH),
               failing_since: Arel.sql(sanitize_sql(['COALESCE(failing_since, ?)', now])),
               consecutive_failures: Arel.sql('consecutive_failures + 1'))
  end

  def self.record_skipped(keys)
    now = Time.current
    Array(keys).each { |key| write(key, last_outcome: Outcomes::SKIPPED, last_run_at: now) }
  end

  # A single UPDATE, so that the failure counter and failing_since are
  # computed by the database rather than read, changed and written back.
  def self.write(key, attributes)
    record = find_by(key:) || create_or_find_by!(key:)
    where(id: record.id).update_all(attributes.merge(updated_at: Time.current))
  rescue StandardError => e
    Sentry.capture_exception e, extra: { process_health_key: key }
  end
  private_class_method :write

  def failing?
    last_outcome == Outcomes::FAILED
  end

  def skipped?
    last_outcome == Outcomes::SKIPPED
  end
end
