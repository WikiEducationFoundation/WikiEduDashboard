# Stage 2: run ClassifyPreexistingAiText on the alerts stage 1 (triage.rb) marked as
# candidates, plus a fixed random sample of the rest to estimate what triage misses.
#
# Run: bin/rails runner docs/analytics_scripts/ai_alert_preexisting/classify.rb
# Reads data/triage.jsonl and appends to data/classified.jsonl, skipping alerts
# already in it, so an interrupted run picks up where it stopped.
#
# Wikipedia requests per alert, one at a time: the edit's diff and its parse (or the
# whole revision, for a page creation), the page before the edit, and when that
# doesn't account for the flagged text, the assigned article (two requests) and one
# exact-phrase search (two requests).
#
# The text is extracted again with today's GetRevisionPlaintext, and Pangram's
# stored window offsets are mapped onto it. When extraction has changed since the
# alert, the offsets fall past the text's end and the mapping is approximate;
# each row records that.

require 'json'
require "#{Rails.root}/lib/ai/pangram_window_segments"

DIR = Rails.root.join('docs/analytics_scripts/ai_alert_preexisting/data')
TRIAGE = DIR.join('triage.jsonl')
OUT = DIR.join('classified.jsonl')
SAMPLE_SIZE = 150
SEED = 20261214
FLAG_THRESHOLD = 0.9 # CheckRevisionWithPangram#ai_likely?
PAUSE = 0.3
# Follow-up answers that say the text was already there. Only the match is kept.
# (\s, not spaces: the x flag ignores literal spaces.)
ALREADY_THERE = /already\s(?:there|in|existed|on)|pre-?existing|copied\s(?:it|the|from)|
                 existing\s(?:text|article|content)|was(?:n.t|\snot)\s(?:my|mine)|
                 did(?:n.t|\snot)\swrite|original\sarticle|live\sarticle/ix

# Creating an exercise, outline or talk page is how most of those pages start, so a
# page creation makes an alert a candidate only where a whole article could have
# been pasted in.
COPYABLE_PAGE_TYPES = %w[sandbox draft mainspace unknown].freeze

def candidate?(row)
  reasons = row['reasons']
  (reasons - ['page_creation']).any? ||
    (reasons.include?('page_creation') && COPYABLE_PAGE_TYPES.include?(row['page_type']))
end

triage = File.foreach(TRIAGE).map { |line| JSON.parse(line) }.reject { |row| row['error'] }
candidates, others = triage.partition { |row| candidate?(row) }
sample = others.sort_by { |row| row['alert_id'] }.sample(SAMPLE_SIZE, random: Random.new(SEED))
selected = candidates.map { |row| row.merge('selection' => 'candidate') } +
           sample.map { |row| row.merge('selection' => 'sample') }

done = Set.new
File.foreach(OUT) { |line| row = JSON.parse(line); done << row['alert_id'] unless row['error'] } if File.exist?(OUT)
todo = selected.reject { |row| done.include?(row['alert_id']) }
todo = todo.first(ENV["LIMIT"].to_i) if ENV["LIMIT"] # for a trial run
puts "#{candidates.size} candidates, #{sample.size} sampled of #{others.size} others; " \
     "#{todo.size} to classify"

WIKI = Wiki.find_by(language: 'en', project: 'wikipedia')

def followup_says_already_there?(alert)
  alert.followups.values.any? { |answers| answers.to_s.match?(ALREADY_THERE) }
end

def flagged_windows(alert, plain_text)
  score = RevisionAiScore.find_by(revision_id: alert.revision_id, article_id: alert.article_id,
                                  check_origin: CheckRevisionWithPangram::PRODUCTION_ORIGINS)
  windows = score&.details&.dig('windows').to_a
  segments = PangramWindowSegments.new(plain_text, windows)
  texts = windows.each_index.map do |i|
    segments.parts.select { |part| part[:window] == i }.pluck(:text).join
  end
  flagged = windows.each_index.select { |i| windows[i]['ai_assistance_score'].to_f > FLAG_THRESHOLD }
  { score:, approximate: segments.approximate?,
    windows: flagged.map { |i| { score: windows[i]['ai_assistance_score'], text: texts[i] } } }
end

def outcome(result)
  return 'unchanged' unless result[:preexisting]

  result[:source] == 'same_page' ? 'new_type_no_email' : 'new_type_with_email'
end

def classify(row)
  alert = AiEditAlert.find(row['alert_id'])
  plaintext = GetRevisionPlaintext.new(alert.revision_id, WIKI, from_rev: row['parent_id'])
  # A revision deleted since the alert has no text to check.
  return row.slice('alert_id', 'selection').merge(outcome: 'unavailable') if plaintext.plain_text.nil?

  flagged = flagged_windows(alert, plaintext.plain_text.to_s)
  result = ClassifyPreexistingAiText.new(
    wiki: WIKI, flagged_texts: flagged[:windows].pluck(:text), page_title: alert.article_title,
    page_id: alert.article&.mw_page_id,
    parent_rev_id: row['parent_id'], rev_time: flagged[:score]&.revision_datetime || alert.created_at,
    user_id: alert.user_id, course_id: alert.course_id
  ).result
  windows = flagged[:windows].zip(result[:windows]).map { |window, report| window.merge(report || {}) }
  row.slice('alert_id', 'revision_id', 'parent_id', 'page_title', 'page_type', 'created_at',
            'reasons', 'change_kinds', 'selection')
     .merge(username: alert.user&.username, course_slug: alert.course&.slug,
            pangram_url: alert.pangram_url, prior_alert_for_page: alert.prior_alert_id_for_page,
            followup_says_already_there: followup_says_already_there?(alert),
            plain_text_length: plaintext.plain_text.to_s.length,
            approximate_windows: flagged[:approximate], outcome: outcome(result),
            source: result[:source], references: result[:references], windows:)
end

File.open(OUT, 'a') do |out|
  todo.each_with_index do |row, index|
    begin
      out.puts classify(row).to_json
    rescue MediawikiApi::ApiError, Faraday::Error, ActiveRecord::RecordNotFound => e
      out.puts({ alert_id: row['alert_id'], error: "#{e.class}: #{e.message}" }.to_json)
    end
    out.flush
    puts "#{index + 1}/#{todo.size}" if ((index + 1) % 50).zero?
    sleep PAUSE
  end
end
puts 'done'
