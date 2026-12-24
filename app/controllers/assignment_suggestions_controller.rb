# frozen_string_literal: true

class AssignmentSuggestionsController < ApplicationController
  before_action :require_signed_in

  def create
    assignment = Assignment.find(form_params[:assignment_id])
    verify_creation_permission(assignment)
    suggestion = AssignmentSuggestion.new(text: form_params[:text], assignment:,
                                          user: current_user)
    suggestion.save
    respond_to do |format|
      resp = { id: suggestion.id }
      if assignment.assigned_for_editing? && current_user.instructor?(assignment.course)
        resp[:addressed] = suggestion.addressed
      end
      format.json { render json: resp }
    end
  end

  def address
    suggestion = AssignmentSuggestion.find_by(
      id: params[:id], assignment_id: params[:assignment_id]
    )
    return head :not_found unless suggestion

    assignment = suggestion.assignment
    raise NotPermittedError unless assignment.assigned_student?(current_user)
    raise NotPermittedError unless assignment.course.instructors.exists?(id: suggestion.user_id)

    suggestion.update!(addressed: true)
    head :no_content
  end

  def destroy
    suggestion = AssignmentSuggestion.find(params[:id])
    verify_deletion_permission(suggestion)
    suggestion.destroy!
    head :ok
  end

  private

  def form_params
    params.require(:feedback).permit(:text, :assignment_id, :user_id)
  end

  # Suggestions come from people in the course: classmates, reviewers,
  # instructors and staff. The author is always the signed-in user.
  def verify_creation_permission(assignment)
    course = assignment.course
    return if current_user.nonvisitor?(course) || current_user.can_edit?(course)
    raise ActionController::InvalidAuthenticityToken, 'Unauthorized'
  end

  def verify_deletion_permission(suggestion)
    return if current_user.admin?
    return if suggestion.user_id == current_user.id
    exception = ActionController::InvalidAuthenticityToken.new('Unauthorized')
    raise exception
  end
end
