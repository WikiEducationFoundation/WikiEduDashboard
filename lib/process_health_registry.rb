# frozen_string_literal: true

require_dependency "#{Rails.root}/lib/grant_id_list"

#= The background processes shown on the admin process health page, with how
# long each can go without succeeding before it counts as stale. A process
# that stops running without raising (its cron entry is gone, its queue is
# stuck, its worker is down) never records a failure, so staleness is the only
# way to notice it.
#
# Thresholds are the longest normal gap between runs plus some slack. Keys are
# the class names that ProcessHealthCheck records under:
# - :scheduled and :daily_update entries are Sidekiq workers, recorded by
#   ProcessHealthMiddleware.
# - :constant_update entries are steps of ConstantUpdate (TrackedSteps).
# - :inbound_email is EmailProcessor, recorded by EmailProcessor#process.
#
# spec/lib/process_health_registry_spec.rb fails when a job in
# config/schedule.yml or a step of ConstantUpdate is missing from this list.
class ProcessHealthRegistry
  Entry = Struct.new(:key, :group, :stale_after, :enabled, keyword_init: true) do
    def enabled?
      enabled.nil? || enabled.call
    end
  end

  GROUPS = %i[scheduled constant_update daily_update inbound_email].freeze

  WIKI_ED = -> { Features.wiki_ed? }
  CANVAS = -> { Features.canvas_integration? }
  GRANT_IDS = -> { !Features.wiki_ed? && GrantIdList.configured? }

  CONSTANT_UPDATE = 1.hour
  DAILY = 36.hours
  WEEKLY = 8.days

  SCHEDULED = [
    ['ScheduleCourseUpdatesWorker', 1.hour],
    ['WikiWhoHealthCheckWorker', 1.hour],
    ['ConstantUpdateWorker', CONSTANT_UPDATE],
    ['DailyUpdateWorker', DAILY],
    ['SurveyUpdateWorker', 5.days], # Monday to Thursday
    ['TicketNotificationsWorker', 4.days], # weekdays
    ['DefaultCampaignUpdateWorker', 190.days, WIKI_ED], # January 1 and July 1
    ['MarkPurgeableCoursesWorker', WEEKLY],
    ['RefreshGrantIdsWorker', DAILY, GRANT_IDS],
    ['LtiDailyRosterSyncWorker', DAILY, CANVAS],
    ['LtiPeriodicGradeSyncWorker', 3.hours, CANVAS],
    ['FacilitatorStatUpdateWorker', WEEKLY]
  ].freeze

  CONSTANT_UPDATE_STEPS = [
    ['AssignmentUpdater'],
    ['PlagiabotImporter'],
    ['RatingImporter'],
    ['CheckAssignmentStatus', WIKI_ED],
    ['StudentGreetingChecker', WIKI_ED],
    ['ArticlesForDeletionMonitor'],
    ['DiscretionarySanctionsMonitor'],
    ['DYKNominationMonitor'],
    ['GANominationMonitor'],
    ['HighQualityArticleMonitor'],
    ['ProtectedArticleMonitor'],
    ['CourseAlertManager'],
    ['SurveyResponseAlertManager'],
    ['BlockedUserMonitor'],
    ['DeUserfyingEditAlertMonitor'],
    ['MedicineArticleMonitor', WIKI_ED]
  ].freeze

  # Enqueued by DailyUpdate.
  DAILY_UPDATE_WORKERS = [
    ['UpdateUsersWorker'],
    ['UpdateCommonsUploadsWorker'],
    ['FindAssignmentsWorker'],
    ['ImportRatingsWorker'],
    ['WikiDiscouragedArticleWorker', WIKI_ED],
    ['OverdueTrainingAlertWorker', WIKI_ED],
    ['MainspaceAiFollowupWorker', WIKI_ED],
    ['UpdateRetentionStatsWorker', WIKI_ED],
    ['SalesforceSyncWorker', WIKI_ED],
    ['RetainedEditorCheckWorker'],
    ['SystemStatUpdateWorker']
  ].freeze

  # The quietest gap between inbound support emails over four months of
  # Wiki Education Dashboard tickets was about a day.
  INBOUND_EMAIL_KEY = 'EmailProcessor'
  INBOUND_EMAIL_STALE_AFTER = 3.days

  def self.all
    @all ||= [
      *SCHEDULED.map { |key, stale_after, enabled| entry(key, :scheduled, stale_after, enabled) },
      *CONSTANT_UPDATE_STEPS.map do |key, enabled|
        entry(key, :constant_update, CONSTANT_UPDATE, enabled)
      end,
      *DAILY_UPDATE_WORKERS.map { |key, enabled| entry(key, :daily_update, DAILY, enabled) },
      entry(INBOUND_EMAIL_KEY, :inbound_email, INBOUND_EMAIL_STALE_AFTER, WIKI_ED)
    ].freeze
  end

  def self.enabled
    all.select(&:enabled?)
  end

  # Sidekiq workers whose runs ProcessHealthMiddleware records.
  def self.tracked_worker?(class_name)
    worker_keys.include?(class_name)
  end

  def self.worker_keys
    @worker_keys ||= all.select { |entry| %i[scheduled daily_update].include?(entry.group) }
                        .map(&:key).to_set.freeze
  end

  def self.entry(key, group, stale_after, enabled)
    Entry.new(key:, group:, stale_after:, enabled:).freeze
  end
  private_class_method :entry
end
