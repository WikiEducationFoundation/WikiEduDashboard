# frozen_string_literal: true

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

  # GPTZero's published rate for a hallucination check.
  CREDITS_PER_WORD = 4
  CREDITS_PER_REFERENCE = 400

  # How many checks the admin AI tools page lists.
  RECENT_LIMIT = 20

  validates :status, inclusion: { in: STATUSES }
  validates :document, presence: true

  def self.recent
    includes(:requester).order(id: :desc).limit(RECENT_LIMIT)
  end

  def finished?
    [COMPLETE, FAILED].include?(status)
  end

  # What GPTZero should charge, from its published rate. GPTZero doesn't say
  # how it counts references, so this uses the reference-list entries we sent;
  # it is unknown for pasted text, whose references we don't count.
  def estimated_credits
    return if word_count.nil? || reference_count.nil?
    (word_count * CREDITS_PER_WORD) + (reference_count.to_i * CREDITS_PER_REFERENCE)
  end
end
