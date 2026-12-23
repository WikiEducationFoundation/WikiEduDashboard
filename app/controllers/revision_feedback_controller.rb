# frozen_string_literal: true

require_dependency "#{Rails.root}/lib/revision_feedback_service"
require_dependency "#{Rails.root}/lib/lift_wing_api"
require_dependency "#{Rails.root}/lib/wiki_api/article_content"

class RevisionFeedbackController < ApplicationController
  include CourseHelper

  def index
    assignment = Assignment.find(params['assignment_id'])
    require_course_visible(assignment.course)
    set_user_feedback(assignment)
    @feedback = []
    set_latest_revision_id
    return if @rev_id.nil?
    revision_data = LiftWingApi.new(@wiki).get_revision_data([@rev_id])[@rev_id.to_s]
    @feedback = RevisionFeedbackService.new(revision_data['features']).feedback
    @rating = revision_data['prediction']
  end

  private

  def set_user_feedback(assignment)
    @user_feedback = assignment.assignment_suggestions
    return unless assignment.assigned_for_editing?

    @can_address = assignment.assigned_student?(current_user)
    @instructor_ids = assignment.course.instructors.ids
    @can_view_status = @can_address || @instructor_ids.include?(current_user&.id)
  end

  def set_latest_revision_id
    @wiki = Wiki.find_by(language: 'en', project: 'wikipedia')
    @rev_id = WikiApi::ArticleContent.new(@wiki).latest_revision_id(params['title'])
  end
end
