# frozen_string_literal: true

require 'rails_helper'

describe AssessProcessHealth do
  let(:now) { Time.current }
  let(:health) { described_class.new(now:) }

  before { allow(Features).to receive(:wiki_ed?).and_return(true) }

  def status_of(key)
    health.rows.find { |row| row.entry.key == key }.status
  end

  def create_check(key, **attributes)
    ProcessHealthCheck.create!(key:, last_outcome: 'succeeded', **attributes)
  end

  it 'reports a process with no record yet without counting it as a problem' do
    expect(status_of('DailyUpdateWorker')).to eq(:no_record)
    expect(health.problem_count).to eq(0)
  end

  it 'reports a recent success as ok' do
    create_check('DailyUpdateWorker', last_succeeded_at: 1.hour.ago)
    expect(status_of('DailyUpdateWorker')).to eq(:ok)
  end

  it 'reports a process as stale once it has gone too long without succeeding' do
    create_check('ConstantUpdateWorker', last_succeeded_at: 2.hours.ago)
    create_check('DailyUpdateWorker', last_succeeded_at: 2.hours.ago)
    expect(status_of('ConstantUpdateWorker')).to eq(:stale)
    expect(status_of('DailyUpdateWorker')).to eq(:ok)
  end

  it 'reports failing and skipped processes as problems' do
    create_check('PlagiabotImporter', last_outcome: 'failed', failing_since: 1.day.ago,
                                      last_succeeded_at: 1.day.ago)
    create_check('ArticlesForDeletionMonitor', last_outcome: 'skipped',
                                               last_succeeded_at: 1.minute.ago)
    expect(status_of('PlagiabotImporter')).to eq(:failing)
    expect(status_of('ArticlesForDeletionMonitor')).to eq(:skipped)
    expect(health.problem_rows.map { |row| row.entry.key })
      .to contain_exactly('PlagiabotImporter', 'ArticlesForDeletionMonitor')
    expect(health.problem_count).to eq(2)
  end

  it 'counts overdue course updates as one more problem' do
    create(:course, needs_update: true, flags: { 'update_logs' => {
             1 => { 'start_time' => 3.days.ago.to_datetime, 'end_time' => 3.days.ago.to_datetime }
           } })
    expect(health.course_updates).to be_problem
    expect(health.problem_count).to eq(1)
  end
end
