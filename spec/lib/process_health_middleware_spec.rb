# frozen_string_literal: true

require 'rails_helper'
require "#{Rails.root}/lib/process_health_middleware"

describe ProcessHealthMiddleware do
  let(:middleware) { described_class.new }

  def run(worker, &block)
    middleware.call(worker, {}, 'default', &block)
  end

  it 'records the outcome of a registered worker' do
    expect { run(DailyUpdateWorker.new) { raise StandardError, 'down' } }
      .to raise_error(StandardError)
    expect(ProcessHealthCheck.find_by(key: 'DailyUpdateWorker')).to be_failing

    run(DailyUpdateWorker.new) { nil }
    expect(ProcessHealthCheck.find_by(key: 'DailyUpdateWorker').last_outcome).to eq('succeeded')
  end

  it 'ignores workers that are not registered' do
    ran = false
    run(CourseDataUpdateWorker.new) { ran = true }
    expect(ran).to be(true)
    expect(ProcessHealthCheck.count).to eq(0)
  end
end
