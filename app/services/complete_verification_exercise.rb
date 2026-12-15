# frozen_string_literal: true

# Marks a student's Fact Verification exercise complete once every round is
# done, and does nothing before then: it records `completed_at` on their
# assignment and marks the exercise's training module complete for the
# course. The module has no slides — the exercise in the dashboard is the
# whole of it — so finishing the last round is the completion event: it sets
# both the module's `completed_at` and the per-course `marked_complete` flag
# that course views read.
class CompleteVerificationExercise
  attr_reader :completed

  def initialize(assignment)
    @assignment = assignment
    @completed = false
    perform
  end

  private

  def perform
    summary = SummarizeVerificationRounds.new(user: @assignment.user, course: @assignment.course)
    return unless summary.complete?
    @assignment.update!(completed_at: Time.zone.now) unless @assignment.complete?
    complete_exercise_module
    @completed = true
  end

  # The exercise's module is identified by its launch path, not a hardcoded id.
  def complete_exercise_module
    exercise_modules.each do |training_module|
      tmu = TrainingModulesUsers.create_or_find_by!(user: @assignment.user,
                                                    training_module_id: training_module.id)
      tmu.completed_at ||= Time.zone.now
      tmu.mark_completion(true, @assignment.course_id)
      tmu.save!
    end
  end

  def exercise_modules
    TrainingModule.all.select { |tm| tm.exercise_path == 'verify_claim' }
  end
end
