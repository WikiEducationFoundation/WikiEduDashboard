# frozen_string_literal: true

# == Schema Information
#
# Table name: verification_claim_assignments
#
#  id                    :bigint           not null, primary key
#  user_id               :integer          not null
#  course_id             :integer          not null
#  verification_claim_id :integer          not null
#  created_at            :datetime         not null
#  updated_at            :datetime         not null
#  comments              :text(65535)
#  completed_at          :datetime
#

# Records the pooled VerificationClaim a student in a course is currently
# working on. The verification work itself is submitted as a
# VerificationClaimResponse (keyed per claim). The assignment is a re-pointable
# "current claim" cursor — one row per student per course — so it puts no
# limit on how many claims a student responds to over time.
#
# Being the one row per student per course, it is also where the exercise as a
# whole is recorded: `comments` is the end-of-exercise comments box, and
# `completed_at` is when the student finished the last round.
class VerificationClaimAssignment < ApplicationRecord
  belongs_to :user
  belongs_to :course
  belongs_to :verification_claim

  validates :user_id, uniqueness: { scope: :course_id }

  def complete?
    completed_at.present?
  end
end
