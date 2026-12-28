# frozen_string_literal: true

# The result of taking a claim: the new assignment, so the SPA can transition
# to the taken-claim view without a reload — plus the student's earlier
# response for this claim, if they had already checked a verdict on it.
rounds = ClaimVerification::Rounds.new
if @assignment
  json.assignment { json.partial! 'assignment', assignment: @assignment, rounds: }
else
  json.assignment nil
end

if @response
  json.response do
    json.partial! 'claim_verification_responses/response', response: @response, rounds:
  end
else
  json.response nil
end
