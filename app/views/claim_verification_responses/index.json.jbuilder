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

# Each response carries its claim in full, as the student saw it, so the
# answers can be read against the citation and the source.
json.responses @responses do |response|
  json.username response.user.username
  json.real_name real_names[response.user_id]
  json.claim do
    json.partial! 'claim_verification_exercises/claim', claim: response.verification_claim
  end
  json.partial!('response', response:, rounds:)
end

# A claim taken but not yet answered carries the same claim details, so the
# grader can show what an in-progress student is working on.
json.pending @pending do |assignment|
  json.id assignment.id
  json.username assignment.user.username
  json.real_name real_names[assignment.user_id]
  json.claim do
    json.partial! 'claim_verification_exercises/claim', claim: assignment.verification_claim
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
