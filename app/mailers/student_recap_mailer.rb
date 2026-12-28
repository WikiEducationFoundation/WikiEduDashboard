# frozen_string_literal: true

class StudentRecapMailer < ApplicationMailer
  # Preview-only mailer for the Phase-1 post-course student recap pilot.
  # Scheduling and live email delivery are intentionally omitted until copy
  # and eligibility criteria are finalized.
  def email(course, user, recap: nil)
    @course = course
    @user = user
    @recap = recap || BuildStudentRecap.new(course:, user:).recap
    mail(
      to: @user.email,
      subject: "[PLACEHOLDER - subject line for post-course student recap of #{@course.title}]"
    )
  end
end
