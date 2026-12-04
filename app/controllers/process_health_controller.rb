# frozen_string_literal: true

require_dependency "#{Rails.root}/app/services/assess_process_health"

# Admin-only page showing which background processes (scheduled jobs, steps of
# the constant update, daily update jobs, inbound email, course updates) are
# failing or have stopped running, and since when.
class ProcessHealthController < ApplicationController
  layout 'admin'
  before_action :require_admin_permissions

  def index
    @health = AssessProcessHealth.new
  end
end
