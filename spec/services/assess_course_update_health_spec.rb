# frozen_string_literal: true

require 'rails_helper'

describe AssessCourseUpdateHealth do
  let(:health) { described_class.new }

  def logs_ending(time)
    { 'update_logs' => { 7 => { 'start_time' => (time - 5.minutes).to_datetime,
                                'end_time' => time.to_datetime } } }
  end

  def ready_course(slug, flags)
    create(:course, slug:, needs_update: true, flags:)
  end

  it 'finds courses due for an update that have not finished one in a day, oldest first' do
    ready_course('School/Recent_(term)', logs_ending(1.hour.ago))
    ready_course('School/Overdue_(term)', logs_ending(2.days.ago))
    ready_course('School/Very_overdue_(term)', logs_ending(5.days.ago))

    expect(health.checked_count).to eq(3)
    expect(health.listed.map { |overdue| overdue.course.slug })
      .to eq(['School/Very_overdue_(term)', 'School/Overdue_(term)'])
    expect(health.overdue_since).to be_within(1.second).of(5.days.ago)
  end

  it 'counts a never-updated course only once its first update has had a day to run' do
    ready_course('School/New_(term)', { first_update: { enqueued_at: 1.hour.ago } })
    ready_course('School/Stuck_(term)', { first_update: { enqueued_at: 2.days.ago } })

    expect(health.listed.map { |overdue| overdue.course.slug }).to eq(['School/Stuck_(term)'])
    expect(health.overdue_since).to be_nil
  end

  it 'ignores courses deliberately excluded from updates' do
    ready_course('School/Huge_(term)', logs_ending(5.days.ago).merge(very_long_update: true))
    expect(health).not_to be_problem
  end
end
