# frozen_string_literal: true

#= Runs the steps of an update in order, recording each step's outcome as a
# ProcessHealthCheck under the step's key. When a step raises, the steps after
# it are recorded as skipped and the error is re-raised, so the update fails
# exactly as it would without tracking. Each key must be listed in
# ProcessHealthRegistry to show up on the admin process health page.
class TrackedSteps
  Step = Struct.new(:key, :message, :block)

  def initialize(log: nil)
    @log = log
    @steps = []
  end

  def add(key, message, &block)
    @steps << Step.new(key, message, block)
    self
  end

  def keys
    @steps.map(&:key)
  end

  def run
    @steps.each_with_index do |step, index|
      @log&.call(step.message)
      ProcessHealthCheck.track(step.key, &step.block)
    rescue StandardError
      ProcessHealthCheck.record_skipped(keys.drop(index + 1))
      raise
    end
  end
end
