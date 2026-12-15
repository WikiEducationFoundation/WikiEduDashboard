# frozen_string_literal: true

# == Schema Information
#
# Table name: verification_claim_responses
#
#  id                    :bigint           not null, primary key
#  user_id               :integer          not null
#  course_id             :integer          not null
#  verification_claim_id :integer          not null
#  created_at            :datetime         not null
#  updated_at            :datetime         not null
#  answers               :text(65535)
#  attempts              :text(65535)
#  round                 :string(255)
#  completed_at          :datetime
#

require_dependency "#{Rails.root}/lib/claim_verification/exercise_form"
require_dependency "#{Rails.root}/lib/claim_verification/rounds"

# A student's submitted answers for the fact-verification exercise, done entirely
# in the dashboard (the exercise no longer hands off to a sandbox). Keyed per
# claim — one response per claim a student takes on, resubmittable —
# deliberately NOT one per student per course, so the exercise can grow to
# verifying multiple claims.
#
# The answers are one serialized hash keyed by question id, not a column per
# question, so refining the exercise doesn't touch the database. Which questions
# exist and what each accepts is declared in
# config/claim_verification_exercise.yml; this model enforces that declaration
# rather than restating it.
#
# Since Spring 2027 the claims come in rounds (config/claim_verification_rounds.yml)
# and the student gets feedback on each verdict they check. `answers` holds the
# latest verdict; `attempts` holds every one, in order, as
# { 'verdict' => ..., 'at' => ISO 8601 time }. `round` is the round's key when
# the response was recorded, and is nil for a response from before the rounds.
# `completed_at` is set when the round is done.
class VerificationClaimResponse < ApplicationRecord
  belongs_to :user
  belongs_to :course
  belongs_to :verification_claim

  serialize :answers, type: Hash
  serialize :attempts, type: Array

  validates :user_id, uniqueness: { scope: %i[course_id verification_claim_id] }
  validate :answers_are_what_the_exercise_asked

  # One question's answer, or nil where the exercise didn't ask it (an
  # unanswered optional question, or a step the student's path skipped).
  def answer(question_id)
    answers[question_id.to_s]
  end

  # Adds a checked verdict to the end of the attempts.
  def record_attempt(verdict, at: Time.zone.now)
    self.attempts = attempts + [{ 'verdict' => verdict, 'at' => at.iso8601 }]
  end

  # Whether the latest verdict is the right one for this claim's round.
  def correct?
    ClaimVerification::Rounds.new.correct?(verification_claim_id, answer('verdict'))
  end

  def done?
    completed_at.present?
  end

  # Recorded before the exercise had rounds, under the Fall 2026 form.
  def legacy?
    round.nil?
  end

  private

  def answers_are_what_the_exercise_asked
    ClaimVerification::ExerciseForm.new.errors_in(answers).each do |message|
      errors.add(:answers, message)
    end
  end
end
