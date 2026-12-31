# frozen_string_literal: true

require 'rails_helper'

describe NewInstructorEnrollmentMailer do
  let(:course) { create(:course, slug: 'Example_University/Example_Course_(Fall_2026)') }
  let(:staffer) { create(:user, username: 'Staffer', email: 'staffer@wikiedu.org') }
  let(:adder) { create(:user, username: 'FirstInstructor', email: 'first@example.edu') }
  let(:new_instructor) { create(:user, username: 'NewInstructor', email: 'new@example.edu') }

  describe '.send_staff_alert' do
    before do
      ActionMailer::Base.deliveries.clear
      SpecialUsers.set_user('classroom_program_manager', staffer.username)
      allow(Features).to receive(:email?).and_return(true)
    end

    it 'includes the instructor real name and role description from the enrollment record' do
      create(:courses_user,
             course:,
             user: new_instructor,
             role: CoursesUsers::Roles::INSTRUCTOR_ROLE,
             real_name: 'Dr. Jane Doe',
             role_description: 'Co-instructor')

      expect do
        described_class.send_staff_alert(course:, adder:, new_instructor:)
      end.to change { ActionMailer::Base.deliveries.count }.by(1)

      mail = ActionMailer::Base.deliveries.last
      expect(mail.to).to eq([staffer.email])
      expect(mail.reply_to).to eq([adder.email])
      expect(mail.subject).to eq("New instructor added for #{course.slug}")
      expect(mail.body.encoded).to include('Name: Dr. Jane Doe')
      expect(mail.body.encoded).to include('Role: Co-instructor')
    end

    it 'does not deliver when email feature is disabled' do
      allow(Features).to receive(:email?).and_return(false)

      expect do
        described_class.send_staff_alert(course:, adder:, new_instructor:)
      end.not_to change { ActionMailer::Base.deliveries.count }
    end
  end
end
