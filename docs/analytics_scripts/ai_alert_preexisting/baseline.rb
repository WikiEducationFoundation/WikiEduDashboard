# Stage 3: for each alert stage 2 would change, check whether the flagged text was
# already there when the course started, not just at the time of the edit. Text in
# the page or article before the course began wasn't written by the student or a
# classmate; text that appeared during the term may have been the student's own,
# added in earlier edits too small to check.
#
# Run (after classify.rb): bin/rails runner docs/analytics_scripts/ai_alert_preexisting/baseline.rb
# Writes data/baseline.jsonl, skipping alerts already in it.
#
# Wikipedia requests per alert, one at a time: for each page compared in stage 2,
# plus the assigned article, the revision current at the course start and its text.

require 'json'
require "#{Rails.root}/lib/wiki_api"
require "#{Rails.root}/lib/ai/preexisting_text_matcher"

DIR = Rails.root.join('docs/analytics_scripts/ai_alert_preexisting/data')
OUT = DIR.join('baseline.jsonl')
THRESHOLD = ClassifyPreexistingAiText::COVERAGE_THRESHOLD
PAUSE = 0.3
WIKI = Wiki.find_by(language: 'en', project: 'wikipedia')
API = WikiApi.new(WIKI)

rows = File.foreach(DIR.join('classified.jsonl')).map { |line| JSON.parse(line) }
           .select { |row| row['outcome'].to_s.start_with?('new_type') }
done = File.exist?(OUT) ? File.foreach(OUT).to_set { |line| JSON.parse(line)['alert_id'] } : Set.new
todo = rows.reject { |row| done.include?(row['alert_id']) }
puts "#{todo.size} changed alerts to check"

# Skips the edited page itself: a sandbox later moved to an article title carries its
# history there.
def revision_at(title, time, page_id)
  response = API.query(prop: 'revisions', titles: title, redirects: true, rvlimit: 1,
                       rvdir: 'older', rvstart: time.utc.iso8601, rvprop: 'ids')
  page = response&.data&.dig('pages')&.values&.first
  return if page.nil? || (page['pageid'].to_i == page_id.to_i && page_id)

  page.dig('revisions')&.first&.dig('revid')
end

def assigned_title(alert)
  title = alert.article_title.to_s.tr('_', ' ')
  Assignment.where(user_id: alert.user_id, course_id: alert.course_id).find do |assignment|
    next if assignment.sandbox_url.blank?

    sandbox = assignment.sandbox_pagename.tr('_', ' ')
    title == sandbox || title.start_with?("#{sandbox}/")
  end&.article_title&.tr('_', ' ')
end

File.open(OUT, 'a') do |out|
  todo.each do |row|
    alert = AiEditAlert.find(row['alert_id'])
    start = alert.course.start
    titles = (row['references'].pluck('title') + [assigned_title(alert)]).compact.uniq
    page_title = alert.article_title.to_s.tr('_', ' ')
    references = titles.each_with_object({}) do |title, refs|
      # The edited page itself, at course start, is fine; another title that resolves
      # to it (a later move) is not.
      rev_id = revision_at(title, start, title == page_title ? nil : alert.article&.mw_page_id)
      sleep PAUSE
      next unless rev_id

      refs["#{title} (#{rev_id})"] = GetRevisionPlaintext.new(rev_id, WIKI, diff_mode: false).plain_text.to_s
      sleep PAUSE
    end
    matcher = PreexistingTextMatcher.new(references)
    measurable = row['windows'].map { |w| w['text'].to_s }.select { |t| PreexistingTextMatcher.measurable?(t) }
    coverage = measurable.map { |text| matcher.coverage(text).round(3) }
    out.puts({ alert_id: row['alert_id'], course_start: start, baseline_references: references.keys,
               baseline_coverage: coverage,
               before_course: coverage.any? && coverage.all? { |c| c >= THRESHOLD } }.to_json)
    out.flush
  rescue MediawikiApi::ApiError, Faraday::Error => e
    out.puts({ alert_id: row['alert_id'], error: "#{e.class}: #{e.message}" }.to_json)
  end
end
puts 'done'
