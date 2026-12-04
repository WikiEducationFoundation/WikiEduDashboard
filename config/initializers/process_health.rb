# frozen_string_literal: true

require "#{Rails.root}/lib/process_health_middleware"

# Records how scheduled and daily-update jobs end, for the admin process
# health page. See ProcessHealthRegistry.
Sidekiq.configure_server do |config|
  config.server_middleware do |chain|
    chain.add ProcessHealthMiddleware
  end
end
