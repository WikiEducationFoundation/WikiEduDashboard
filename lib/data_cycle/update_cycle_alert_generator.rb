# frozen_string_literal: true

require_dependency "#{Rails.root}/lib/alerts/articles_for_deletion_monitor"
require_dependency "#{Rails.root}/lib/alerts/d_y_k_nomination_monitor"
require_dependency "#{Rails.root}/lib/alerts/g_a_nomination_monitor"
require_dependency "#{Rails.root}/lib/alerts/course_alert_manager"
require_dependency "#{Rails.root}/lib/alerts/survey_response_alert_manager"
require_dependency "#{Rails.root}/lib/alerts/discretionary_sanctions_monitor"
require_dependency "#{Rails.root}/lib/alerts/high_quality_article_monitor"
require_dependency "#{Rails.root}/lib/alerts/protected_article_monitor"
require_dependency "#{Rails.root}/lib/alerts/blocked_user_monitor"
require "#{Rails.root}/lib/alerts/de_userfying_edit_alert_monitor"
require "#{Rails.root}/lib/alerts/medicine_article_monitor"

# Adds the alert-generating steps to an update's TrackedSteps. Each step is
# keyed by the class that does the work, so the admin process health page can
# show which monitor is failing.
module UpdateCycleAlertGenerator
  def add_alert_steps(steps)
    add_article_alert_steps(steps)
    add_course_and_user_alert_steps(steps)
    add_med_article_alert_step(steps) if Features.wiki_ed?
  end

  # rubocop:disable Metrics/MethodLength
  def add_article_alert_steps(steps)
    steps.add('ArticlesForDeletionMonitor', 'Generating AfD alerts') do
      ArticlesForDeletionMonitor.create_alerts_for_course_articles
    end
    steps.add('DiscretionarySanctionsMonitor', 'Generating discretionary sanctions alerts') do
      DiscretionarySanctionsMonitor.create_alerts_for_course_articles
    end
    steps.add('DYKNominationMonitor', 'Generating DYK alerts') do
      DYKNominationMonitor.create_alerts_for_course_articles
    end
    steps.add('GANominationMonitor', 'Generating Good Article nomination alerts') do
      GANominationMonitor.create_alerts_for_course_articles
    end
    steps.add('HighQualityArticleMonitor', 'Generating GA and FA edit alerts') do
      HighQualityArticleMonitor.create_alerts_for_course_articles
    end
    steps.add('ProtectedArticleMonitor', 'Generating protected article alerts') do
      ProtectedArticleMonitor.create_alerts_for_assigned_articles
    end
  end
  # rubocop:enable Metrics/MethodLength

  def add_course_and_user_alert_steps(steps)
    steps.add('CourseAlertManager', 'Generating course alerts') do
      CourseAlertManager.generate_course_alerts
    end
    steps.add('SurveyResponseAlertManager', 'Generating survey response alerts') do
      SurveyResponseAlertManager.new.create_alerts
    end
    steps.add('BlockedUserMonitor', 'Generate blocked user alerts') do
      BlockedUserMonitor.create_alerts_for_recently_blocked_users
    end
    steps.add('DeUserfyingEditAlertMonitor', 'Generate de-userfying edits alerts') do
      DeUserfyingEditAlertMonitor.create_alerts_for_deuserfying_edits
    end
  end

  def add_med_article_alert_step(steps)
    steps.add('MedicineArticleMonitor', 'Generate WP Medicine article assignment without ' \
                                        'medical content training module alert') do
      MedicineArticleMonitor.create_alerts_for_no_med_training_for_course
    end
  end
end
