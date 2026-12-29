# frozen_string_literal: true

#= Admin-only controller for viewing and setting course flags and needs_update
class CourseFlagsController < ApplicationController
  respond_to :html
  before_action :require_admin_permissions
  before_action :set_course, only: %i[show update enqueue_non_full_update]

  MANAGEABLE_FLAGS = %i[use_acuwt very_long_update debug_updates].freeze

  def index; end

  def show
    @manageable_flags = MANAGEABLE_FLAGS
  end

  def update
    return redirect_to(course_flags_path, flash: { error: 'Course not found' }) if @course.nil?
    MANAGEABLE_FLAGS.each do |flag|
      @course.flags[flag] = params[flag] == '1'
    end
    @course.needs_update = params[:needs_update] == '1'
    # A full update rebuilds the course's timeslices, so it also moves legacy courses to ACUWT.
    @course.flags[:use_acuwt] = true if @course.needs_update
    @course.save
    redirect_to course_flags_show_path(course_id: @course.id),
                notice: "Flags updated for course #{@course.slug}"
  end

  def enqueue_non_full_update
    return redirect_to(course_flags_path, flash: { error: 'Course not found' }) if @course.nil?
    timeslice = @course.course_wiki_timeslices.where(revision_count: 0).last ||
                @course.course_wiki_timeslices.last
    if timeslice.nil?
      return redirect_to(
        course_flags_show_path(course_id: @course.id),
        flash: { error: "No timeslices found for course #{@course.slug}" }
      )
    end

    timeslice.update!(needs_update: true)
    redirect_to course_flags_show_path(course_id: @course.id),
                notice: "Non-full update enqueued for course #{@course.slug}"
  end

  private

  def set_course
    return unless params[:course_id].present?
    @course = Course.find(params[:course_id])
  rescue ActiveRecord::RecordNotFound
    redirect_to course_flags_path, flash: { error: 'Course not found' }
  end
end
