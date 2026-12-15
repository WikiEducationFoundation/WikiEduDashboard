# frozen_string_literal: true

# A student's answers on one claim, as a hash keyed by question id. Only the
# questions the exercise actually asked them are present, so the SPA renders
# the summary by walking the form definition and skipping whatever isn't here.
#
# A response from before the exercise had rounds is `legacy` and has nothing
# more. Otherwise it also carries every verdict checked (`attempts`), which
# round it is in, whether the latest verdict is correct, and the feedback for
# it. The round's key is left out: it names the kind of claim, which is the
# answer. `rounds` is a ClaimVerification::Rounds, passed in when rendering
# many responses so the config is read once.
rounds = local_assigns[:rounds] || ClaimVerification::Rounds.new

json.call(response, :id, :answers, :created_at, :updated_at, :completed_at)
json.legacy response.legacy?
unless response.legacy?
  claim_id = response.verification_claim_id
  verdict = response.answer('verdict')
  json.attempts response.attempts
  json.round_number rounds.round_keyed(response.round)&.number
  json.correct rounds.correct?(claim_id, verdict)
  json.feedback rounds.feedback(claim_id, verdict)
end
