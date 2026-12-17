# frozen_string_literal: true

# The Fact Verification exercise's Spring 2027 shape: three rounds of
# hand-picked claims (config/claim_verification_rounds.yml), with feedback on
# every verdict a student tries.
#
# On a claim's response:
# - attempts: every verdict the student checked, in order, with when; the
#   answers hash keeps only the latest
# - round: the round's key when the response was recorded, so later edits to
#   the rounds config don't rewrite history; NULL for responses from before
#   the rounds (Fall 2026)
# - completed_at: when the round was done (correct verdict, or a wrong one
#   with the student's disagreement)
#
# On the assignment, the student's one record of the exercise per course:
# - comments: the "any other comments" box, now asked once at the end
# - completed_at: when the last round was done
class AddRoundsToVerificationClaimRecords < ActiveRecord::Migration[8.1]
  def change
    change_table :verification_claim_responses, bulk: true do |t|
      t.text :attempts
      t.string :round
      t.datetime :completed_at
    end

    change_table :verification_claim_assignments, bulk: true do |t|
      t.text :comments
      t.datetime :completed_at
    end
  end
end
