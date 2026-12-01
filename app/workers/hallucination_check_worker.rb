# frozen_string_literal: true

require_dependency "#{Rails.root}/app/services/run_hallucination_check"

# Runs a HallucinationCheck in the background. GPTZero bills each check, so
# the job is not retried.
class HallucinationCheckWorker
  include Sidekiq::Worker
  # Off the default queue, as for Article Audits: a check can take minutes.
  sidekiq_options queue: 'report_csv', lock: :until_executed, retry: 0

  def perform(check_id)
    check = HallucinationCheck.find_by(id: check_id)
    return if check.nil?
    RunHallucinationCheck.new(check)
  rescue StandardError => e
    check&.update(status: HallucinationCheck::FAILED, error: "#{e.class}: #{e.message}",
                  completed_at: Time.zone.now)
    raise e
  end
end
