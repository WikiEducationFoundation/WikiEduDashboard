# frozen_string_literal: true

module ProcessHealthHelper
  ROW_CLASSES = {
    failing: 'table-row--danger',
    skipped: 'table-row--warning',
    stale: 'table-row--warning'
  }.freeze

  def process_health_row_class(status)
    ROW_CLASSES[status]
  end

  # An absolute UTC time, with how long ago it was on hover.
  def process_health_time(time)
    return t('process_health.never') if time.nil?
    tag.time(time.utc.strftime('%Y-%m-%d %H:%M UTC'),
             datetime: time.utc.iso8601, title: time_ago_in_words(time))
  end
end
