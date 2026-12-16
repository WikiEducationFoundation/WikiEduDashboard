# frozen_string_literal: true

module UpdateServiceErrorHelper
  ERROR_STATS_MUTEX = Mutex.new
  def sentry_tag_uuid
    @sentry_tag_uuid ||= SecureRandom.uuid
  end

  def error_count
    @error_count ||= 0
  end

  def update_error_stats(new_errors_count = 1)
    ERROR_STATS_MUTEX.synchronize do
      @error_count = error_count + new_errors_count
    end
  end

  def reference_counter_403_count
    @reference_counter_403_count ||= 0
  end

  def record_reference_counter_403(count = 1)
    @reference_counter_403_count = reference_counter_403_count + count
  end

  def too_many_requests_count
    @too_many_requests_count ||= 0
  end

  def record_too_many_requests(count = 1)
    @too_many_requests_count = too_many_requests_count + count
  end

  # True the first time a given Replica failure kind is seen in this update,
  # false for every repeat (see Replica#report_failure).
  def first_replica_failure?(kind)
    @replica_failures_seen ||= Set.new
    !@replica_failures_seen.add?(kind).nil?
  end

  def sentry_tags
    { update_service_id: sentry_tag_uuid, course: @course.slug }
  end
end
