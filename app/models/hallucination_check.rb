# frozen_string_literal: true

require_dependency "#{Rails.root}/lib/gptzero_api"

# A GPTZero hallucination check of one document, requested from the admin AI
# tools page and run by HallucinationCheckWorker. `document` is the text sent
# to GPTZero: for a wiki URL, the revision's (or diff's) prose with its in-text
# citation markers and reference list (see HallucinationCheckDocument); for
# pasted text, the text as given. `result` is GPTZero's response without the
# echoed input text.
class HallucinationCheck < ApplicationRecord
  belongs_to :wiki, optional: true
  belongs_to :requester, class_name: 'User', optional: true

  serialize :result, coder: JSON

  QUEUED = 'queued'
  RUNNING = 'running'
  COMPLETE = 'complete'
  FAILED = 'failed'
  STATUSES = [QUEUED, RUNNING, COMPLETE, FAILED].freeze
  # Shown, never stored, for a running check whose job is gone (see #lost?).
  LOST = 'lost'
  # The GPTZero call can't outlast its timeout, so a check still running this
  # long after it started has no job left to finish it.
  LOST_AFTER = GptzeroApi::HALLUCINATION_CHECK_TIMEOUT.seconds + 5.minutes

  # GPTZero's published rate for a hallucination check.
  CREDITS_PER_WORD = 4
  CREDITS_PER_REFERENCE = 400
  # The most a single check may cost: enough for a long, heavily cited article,
  # so that one oversized page can't use up the account's credits.
  MAX_ESTIMATED_CREDITS = 200_000

  # How many checks the admin AI tools page lists.
  RECENT_LIMIT = 20

  validates :status, inclusion: { in: STATUSES }
  validates :document, presence: true

  def self.recent
    includes(:requester).order(id: :desc).limit(RECENT_LIMIT)
  end

  # Credits at GPTZero's published rate for a document of this size.
  def self.credits_for(word_count:, reference_count:)
    (word_count.to_i * CREDITS_PER_WORD) + (reference_count.to_i * CREDITS_PER_REFERENCE)
  end

  def finished?
    [COMPLETE, FAILED].include?(status) || lost?
  end

  # A deploy restarts Sidekiq, which puts a running check's job back in the
  # queue, and the job won't call GPTZero again for a check that has started.
  # A Sidekiq process that dies mid-call leaves a check the same way.
  def lost?
    status == RUNNING && started_at.present? && started_at < LOST_AFTER.ago
  end

  def display_status
    lost? ? LOST : status
  end

  # What GPTZero should charge, from its published rate. GPTZero doesn't say
  # how it counts references, so this uses the reference-list entries we sent;
  # it is unknown for pasted text, whose references we don't count.
  def estimated_credits
    return if word_count.nil? || reference_count.nil?
    self.class.credits_for(word_count:, reference_count:)
  end
end
