# frozen_string_literal: true

# All of a course's exercise activity for the instructor view: submitted
# responses first, then students who have taken a claim but not yet submitted.
# Real names come from the course enrollment records, matching how the
# students tab identifies students to instructors.
real_names = CoursesUsers.where(course: @course).pluck(:user_id, :real_name).to_h
rounds = ClaimVerification::Rounds.new

# The questions the exercise asks, so each response's answers can be shown as
# the questions the student answered.
json.form { json.partial! 'form', form: @form }

# How many rounds the exercise has, for "claim 2 of 3"-style labels.
json.round_count rounds.rounds.length

# The claim each student has taken now, to tell a claim they left for another
# (skipped) from the one they are working on.
current_claims = @assignments.pluck(:user_id, :verification_claim_id).to_h

# Each response carries its claim in full, as the student saw it, so the
# answers can be read against the citation and the source.
json.responses @responses do |response|
  json.username response.user.username
  json.real_name real_names[response.user_id]
  json.claim do
    json.partial! 'claim_verification_exercises/claim', claim: response.verification_claim,
                                                        rounds: response.legacy? ? nil : rounds
  end
  json.partial!('response', response:, rounds:)
  # Left unfinished for another claim: one of the student's claims in the
  # rounds that isn't done and isn't the one they have taken now.
  json.skipped !response.legacy? && !response.done? &&
               current_claims[response.user_id] != response.verification_claim_id
end

# A claim taken but not yet answered carries the same claim details, so the
# grader can show what an in-progress student is working on.
json.pending @pending do |assignment|
  json.id assignment.id
  json.username assignment.user.username
  json.real_name real_names[assignment.user_id]
  json.claim do
    json.partial! 'claim_verification_exercises/claim', claim: assignment.verification_claim,
                                                        rounds:
  end
  json.taken_at assignment.updated_at
end

# The end-of-exercise comments, asked once per student rather than per claim.
json.comments(@assignments.select { |assignment| assignment.comments.present? }) do |assignment|
  json.username assignment.user.username
  json.real_name real_names[assignment.user_id]
  json.comments assignment.comments
  json.completed_at assignment.completed_at
end
