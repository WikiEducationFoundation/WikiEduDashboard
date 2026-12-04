# frozen_string_literal: true

# Adding these model dependencies explicitly is intended to avoid intermittent
# NameError and ciruclar dependency errors
require_dependency "#{Rails.root}/app/models/wiki_content/article"
require_dependency "#{Rails.root}/app/models/wiki_content/revision"
require_dependency "#{Rails.root}/app/models/course"
require_dependency "#{Rails.root}/app/models/course_data/week"
require_dependency "#{Rails.root}/app/models/course_data/block"

require_dependency "#{Rails.root}/lib/data_cycle/batch_update_logging"
require_dependency "#{Rails.root}/lib/data_cycle/tracked_steps"
require_dependency "#{Rails.root}/lib/assignment_updater"
require_dependency "#{Rails.root}/lib/importers/plagiabot_importer"
require_dependency "#{Rails.root}/app/services/check_assignment_status"
require_dependency "#{Rails.root}/lib/importers/rating_importer"
require_dependency "#{Rails.root}/lib/data_cycle/update_cycle_alert_generator"
require_dependency "#{Rails.root}/lib/student_greeting_checker"

# Executes all the steps of 'update_constantly' data import task
class ConstantUpdate
  include BatchUpdateLogging
  include UpdateCycleAlertGenerator

  def initialize
    setup_logger
    return if updates_paused?
    run_update
  end

  private

  def run_update
    log_start_of_update 'Constant update tasks are beginning.'
    update_steps.run
    sparse_log_end_of_update 'Constant update finished.', UpdateLogger.number_of_constant_updates
  # rubocop:disable Lint/RescueException
  rescue Exception => e
    log_end_of_update 'Constant update failed.'
    raise e
  end
  # rubocop:enable Lint/RescueException

  # Each step's outcome is recorded for the admin process health page, under
  # a key listed in ProcessHealthRegistry.
  def update_steps
    steps = TrackedSteps.new(log: method(:log_message))
    add_data_import_steps(steps)
    add_alert_steps(steps) # from UpdateCycleAlertGenerator
    steps
  end

  ###############
  # Data import #
  ###############

  def add_data_import_steps(steps)
    steps.add('AssignmentUpdater', 'Matching assignments to articles and syncing titles') do
      AssignmentUpdater.update_assignment_article_ids_and_titles
    end
    steps.add('PlagiabotImporter', 'Checking for plagiarism in recent revisions') do
      PlagiabotImporter.find_recent_plagiarism
    end
    steps.add('RatingImporter', 'Updating ratings for new articles') do
      RatingImporter.update_new_ratings
    end
    add_wiki_ed_data_import_steps(steps) if Features.wiki_ed?
  end

  def add_wiki_ed_data_import_steps(steps)
    steps.add('CheckAssignmentStatus', 'Updating assignment sandbox statuses') do
      CheckAssignmentStatus.check_current_assignments
    end
    steps.add('StudentGreetingChecker', 'Updating greeting status of ungreeted students') do
      StudentGreetingChecker.check_all_ungreeted_students
    end
  end
end
