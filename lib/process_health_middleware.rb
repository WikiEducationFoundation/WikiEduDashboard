# frozen_string_literal: true

require_dependency "#{Rails.root}/lib/process_health_registry"

#= Sidekiq server middleware that records each run of a worker listed in
# ProcessHealthRegistry as a ProcessHealthCheck. Every attempt counts, so a job
# that keeps failing through its retries shows as failing on every retry.
class ProcessHealthMiddleware
  include Sidekiq::ServerMiddleware

  def call(job_instance, _job, _queue, &)
    key = job_instance.class.name
    return yield unless ProcessHealthRegistry.tracked_worker?(key)

    ProcessHealthCheck.track(key, &)
  end
end
