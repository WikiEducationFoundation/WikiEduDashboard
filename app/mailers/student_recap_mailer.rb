# frozen_string_literal: true

class StudentRecapMailer < ApplicationMailer
  layout false

  # Preview-only mailer for the Phase-1 post-course student recap pilot.
  # Scheduling and live email delivery are intentionally omitted until copy
  # and eligibility criteria are finalized.
  def email(course, user, recap: nil)
    @course = course
    @user = user
    @recap = recap || BuildStudentRecap.new(course:, user:).recap
    mail(
      to: @user.email,
      subject: 'A semester of writing, learning, and making an impact'
    )
  end
end
