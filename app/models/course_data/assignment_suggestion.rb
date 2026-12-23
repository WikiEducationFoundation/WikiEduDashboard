# frozen_string_literal: true
# == Schema Information
#
# Table name: assignment_suggestions
#
#  id            :bigint           not null, primary key
#  text          :text(65535)
#  assignment_id :bigint
#  created_at    :datetime         not null
#  updated_at    :datetime         not null
#  user_id       :integer
#  addressed     :boolean          default(FALSE), not null
#

class AssignmentSuggestion < ApplicationRecord
  belongs_to :assignment
  belongs_to :user
end
