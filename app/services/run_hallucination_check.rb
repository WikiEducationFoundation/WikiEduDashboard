# frozen_string_literal: true

require_dependency "#{Rails.root}/lib/gptzero_api"

# Sends a queued HallucinationCheck's document to GPTZero and stores the
# result. Only a queued check is run: every call is billed, so a job delivered
# twice must not run the check twice.
class RunHallucinationCheck
  # Failures of the call itself. They fail the check; anything else is a bug
  # and is raised.
  CALL_ERRORS = [GptzeroApi::Error, Faraday::Error, JSON::ParserError].freeze

  def initialize(check)
    @check = check
    perform
  end

  private

  def perform
    return unless @check.status == HallucinationCheck::QUEUED

    @check.update!(status: HallucinationCheck::RUNNING, started_at: Time.zone.now)
    result = GptzeroApi.hallucination_check(@check.document)
    # The response echoes the document, which is already stored.
    finish(HallucinationCheck::COMPLETE, result: result.except('inputText'))
  rescue *CALL_ERRORS => e
    finish(HallucinationCheck::FAILED, error: e.message)
  end

  def finish(status, **attributes)
    @check.update!(status:, completed_at: Time.zone.now, **attributes)
  end
end
