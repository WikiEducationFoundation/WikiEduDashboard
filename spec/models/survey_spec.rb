# frozen_string_literal: true

# == Schema Information
#
# Table name: surveys
#
#  id                   :integer          not null, primary key
#  name                 :string(255)
#  created_at           :datetime         not null
#  updated_at           :datetime         not null
#  intro                :text(65535)
#  thanks               :text(65535)
#  open                 :boolean          default(FALSE)
#  closed               :boolean          default(FALSE)
#  confidential_results :boolean          default(FALSE)
#  optout               :text(65535)
#

require 'rails_helper'

describe Survey do
  before do
    @survey = create(:survey)
    @survey.rapidfire_question_groups << create(:question_group)
  end

  describe 'scopes' do
    it 'has and belongs to many QuestionGroups' do
      expect(@survey.rapidfire_question_groups.length).to eq(1)
    end
  end

  describe '#status' do
    context 'when there are no active survey assignments' do
      it 'returns "--"' do
        expect(@survey.status).to eq('--')
      end
    end

    context 'when there are some active survey assignments' do
      let(:n) { 4 }

      it 'returns a string including the active count' do
        n.times { create(:survey_assignment, survey_id: @survey.id) }
        expect(@survey.status).to match(n.to_s)
      end
    end
  end

  describe '#to_csv' do
    let(:user) { create(:user) }
    let(:course) { create(:course) }
    let(:courses_user) { create(:courses_user, course:, user:) }
    let(:survey_assignment) { create(:survey_assignment, survey: @survey) }

    before do
      create(:survey_notification, courses_users_id: courses_user.id,
                                   course_id: course.id,
                                   survey_assignment_id: survey_assignment.id)
      create(:answer_group, question_group: @survey.rapidfire_question_groups.first, user:)
      create(:survey_session, survey: @survey, user:, started_at: 10.minutes.ago,
                              completed_at: 8.minutes.ago, created_at: 2.days.ago)
      create(:survey_session, survey: @survey, user:, started_at: 5.minutes.ago,
                              completed_at: 2.minutes.ago, created_at: 1.day.ago)
    end

    it 'uses the duration of the latest completion session for a user' do
      csv_data = @survey.to_csv
      # 5 minutes to 2 minutes ago = 180 seconds
      expect(csv_data).to include(',180')
    end
  end
end
