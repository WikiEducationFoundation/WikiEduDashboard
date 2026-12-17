# Stage 1: sort Fall 2026 AiEditAlerts that sent email into candidates for
# pre-existing AI text and the rest, from each alert's diff.
#
# Run: bin/rails runner docs/analytics_scripts/ai_alert_preexisting/triage.rb
# Writes data/triage.jsonl next to this script, one line per alert, and skips
# alerts already in it, so an interrupted run picks up where it stopped.
#
# Wikipedia requests: parent revision ids in batches of 50, then one diff
# (action=compare) per alert, one at a time with a pause between.

require 'json'
require "#{Rails.root}/lib/wiki_api/article_content"
require "#{Rails.root}/lib/wiki_api/diff_wikitext_extractor"
require "#{Rails.root}/lib/ai/diff_edit_summary"

SINCE = Time.zone.parse('2026-08-01')
PAUSE = 0.3
OUT = Rails.root.join('docs/analytics_scripts/ai_alert_preexisting/data/triage.jsonl')

# Wikitext a student writing their own draft rarely adds, but that comes along
# when a live article is copied into a sandbox.
ARTICLE_MARKERS = /\{\{\s*(?:short description|infobox|taxobox|speciesbox|automatic taxobox|
                    use [md]dy dates|use (?:british|american|australian|canadian|indian)\s+english|
                    authority control|coord|reflist)\b|\[\[\s*category\s*:/ix

FileUtils.mkdir_p(File.dirname(OUT))
# Rows that recorded an error are tried again.
done = Set.new
File.foreach(OUT) { |line| row = JSON.parse(line); done << row['alert_id'] unless row['error'] } if File.exist?(OUT)

wiki = Wiki.find_by(language: 'en', project: 'wikipedia')
content = WikiApi::ArticleContent.new(wiki)
alerts = AiEditAlert.where('created_at >= ?', SINCE).where.not(email_sent_at: nil)
                    .order(:id).reject { |alert| done.include?(alert.id) }
puts "#{alerts.size} alerts to triage (#{done.size} already done)"

parents = {}
alerts.map(&:revision_id).each_slice(50) do |ids|
  parents.merge!((content.parent_revision_ids(ids) || {}).to_h { |rev, parent| [rev.to_i, parent.to_i] })
  sleep PAUSE
end

def candidate_reasons(alert, parent, extractor)
  reasons = []
  reasons << 'prior_alert_for_page' if alert.prior_alert_id_for_page.present?
  reasons << 'page_creation' if parent.zero?
  return reasons unless extractor

  reasons << 'edited_existing_text' if DiffEditSummary.new(extractor).edit_type == 'edit'
  reasons << 'moved_text' if extractor.moved_text?
  reasons << 'article_markers' if extractor.changed_wikitext.to_s.match?(ARTICLE_MARKERS)
  reasons
end

File.open(OUT, 'a') do |out|
  alerts.each_with_index do |alert, index|
    # parent_revision_ids leaves out page creations (parent 0) and also missing
    # revisions, which therefore show up here as page creations too.
    parent = parents.fetch(alert.revision_id, 0)
    diff = parent.zero? ? nil : content.revision_diff(parent, alert.revision_id)
    extractor = diff && WikiApi::DiffWikitextExtractor.new(diff[:diff_html])
    row = { alert_id: alert.id, revision_id: alert.revision_id, parent_id: parent,
            page_title: alert.article_title, page_type: alert.page_type,
            created_at: alert.created_at, diff_missing: !parent.zero? && diff.nil?,
            change_kinds: extractor&.changes&.map { |c| c[:kind] }&.tally,
            reasons: candidate_reasons(alert, parent, extractor) }
    out.puts row.to_json
    out.flush
    puts "#{index + 1}/#{alerts.size}" if ((index + 1) % 100).zero?
    sleep PAUSE
  rescue MediawikiApi::ApiError, Faraday::Error => e
    out.puts({ alert_id: alert.id, error: "#{e.class}: #{e.message}" }.to_json)
  end
end
puts 'done'
