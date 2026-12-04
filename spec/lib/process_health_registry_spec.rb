# frozen_string_literal: true

require 'rails_helper'
require "#{Rails.root}/lib/process_health_registry"
require "#{Rails.root}/lib/data_cycle/constant_update"
require "#{Rails.root}/lib/data_cycle/daily_update"

# Keeps the admin process health page in step with the processes that run.
describe ProcessHealthRegistry do
  def keys_in(group)
    described_class.all.select { |entry| entry.group == group }.map(&:key)
  end

  before { allow(Features).to receive(:wiki_ed?).and_return(true) }

  it 'lists every job in config/schedule.yml' do
    scheduled = YAML.load_file(Rails.root.join('config/schedule.yml')).values.pluck('class')
    expect(keys_in(:scheduled)).to match_array(scheduled)
  end

  it 'lists every step of the constant update' do
    steps = ConstantUpdate.allocate.send(:update_steps)
    expect(keys_in(:constant_update)).to eq(steps.keys)
  end

  it 'lists every worker the daily update enqueues' do
    enqueued = []
    allow_any_instance_of(Sidekiq::Job::Setter).to receive(:perform_async) do |setter|
      enqueued << setter.instance_variable_get(:@klass).name
    end
    allow(TermRecapEmailScheduler).to receive(:schedule_emails)
    DailyUpdate.new
    expect(keys_in(:daily_update)).to match_array(enqueued)
  end

  it 'names a class for every key' do
    expect(described_class.all.map(&:key)).to all(satisfy { |key| key.safe_constantize })
  end

  it 'tracks Sidekiq workers only for the worker groups' do
    expect(described_class.tracked_worker?('DailyUpdateWorker')).to be(true)
    expect(described_class.tracked_worker?('UpdateUsersWorker')).to be(true)
    expect(described_class.tracked_worker?('ArticlesForDeletionMonitor')).to be(false)
    expect(described_class.tracked_worker?('CourseDataUpdateWorker')).to be(false)
  end

  it 'leaves out processes that do not run on this Dashboard' do
    allow(Features).to receive(:wiki_ed?).and_return(false)
    expect(described_class.enabled.map(&:key))
      .not_to include('SalesforceSyncWorker', 'MedicineArticleMonitor', 'EmailProcessor')
  end
end
