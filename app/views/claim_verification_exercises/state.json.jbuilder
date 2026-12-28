# frozen_string_literal: true

# Exercise state for the course SPA, from SummarizeVerificationRounds: the
# rounds in order, each with its claims to choose from and, once done, the
# response that finished it; the current round's number (null once all are
# done); the claim taken in the current round and the response to it, if any;
# the form; and the end-of-exercise comments. Rounds are identified by number
# only: their keys name the kind of claim, which is the answer.
rounds = ClaimVerification::Rounds.new

json.rounds @summary.rounds do |status|
  json.number status.round.number
  json.done status.done?
  json.claims status.claims do |claim|
    json.partial! 'claim', claim:, rounds:
  end
  if status.response
    json.response do
      json.partial!('claim_verification_responses/response', response: status.response, rounds:)
      json.claim { json.partial! 'claim', claim: status.response.verification_claim, rounds: }
    end
  else
    json.response nil
  end
end

json.current_round @summary.current_round&.round&.number
json.complete @summary.complete?
json.comments @summary.assignment&.comments

if @summary.current_claim
  json.assignment { json.partial! 'assignment', assignment: @summary.assignment, rounds: }
else
  json.assignment nil
end

if @response
  json.response do
    json.partial!('claim_verification_responses/response', response: @response, rounds:)
  end
else
  json.response nil
end

# The questions to ask, so the SPA can render the form without knowing them.
json.form { json.partial! 'claim_verification_responses/form', form: @form }
