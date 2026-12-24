# Writes data/report.html from data/triage.jsonl and data/classified.jsonl: summary
# tables, then one case for each alert whose outcome would change, each near miss
# (a flagged window between NEAR and the classifier's threshold), and each alert
# whose follow-up said the text was already there but that stays unchanged.
#
# Run: ruby docs/analytics_scripts/ai_alert_preexisting/report.rb
# (plain Ruby; no Rails or network needed)

require 'json'
require 'cgi'

DIR = File.join(__dir__, 'data')
THRESHOLD = 0.8 # ClassifyPreexistingAiText::COVERAGE_THRESHOLD
NEAR = 0.5
DASHBOARD = 'https://dashboard.wikiedu.org'
ENWIKI = 'https://en.wikipedia.org'

def read_jsonl(name)
  File.foreach(File.join(DIR, name)).map { |line| JSON.parse(line) }
end

triage = read_jsonl('triage.jsonl')
# Retries append another row. Count each alert once, using its last result.
rows = read_jsonl('classified.jsonl').to_h { |row| [row['alert_id'], row] }.values
classified = rows.reject { |row| row['error'] }
baseline_path = File.join(DIR, 'baseline.jsonl')
BASELINE = File.exist?(baseline_path) ? read_jsonl('baseline.jsonl').reject { |r| r['error'] }.to_h { |r| [r['alert_id'], r] } : {}

# Where the changed cases' text came from, by when it was there.
def origin(row)
  base = BASELINE[row['alert_id']]
  return 'not checked' unless base
  return 'there before the course started' if base['before_course']

  row['prior_alert_for_page'] ? 'added during the term; page alerted before' : 'added during the term; no earlier alert on the page'
end
errors = rows.select { |row| row['error'] } + triage.select { |row| row['error'] }

def h(text) = CGI.escapeHTML(text.to_s)

def max_coverage(row) = row['windows'].to_a.map { |w| w['coverage'].to_f }.max.to_f

def table(headers, data)
  head = headers.map { |col| "<th>#{h col}</th>" }.join
  body = data.map { |r| "<tr>#{r.map { |cell| "<td>#{h cell}</td>" }.join}</tr>" }.join
  "<table><tr>#{head}</tr>#{body}</table>"
end

def crosstab(rows, row_key, col_key)
  cols = rows.map { |r| col_key.call(r) }.uniq.sort
  groups = rows.group_by { |r| row_key.call(r) }.sort_by { |k, v| [-v.size, k.to_s] }
  data = groups.map do |key, group|
    tally = group.map { |r| col_key.call(r) }.tally
    [key, *cols.map { |c| tally[c] || 0 }, group.size]
  end
  [['', *cols, 'total'], data]
end

def highlighted(text, ranges)
  out = +''
  position = 0
  ranges.each do |start, finish|
    out << h(text[position...start]) << "<mark>#{h text[start...finish]}</mark>"
    position = finish
  end
  out << h(text[position..])
end

def reference_link(ref)
  "<a href=\"#{ENWIKI}/w/index.php?oldid=#{ref['rev_id']}\">#{h ref['title']}</a> (#{h ref['kind']})"
end

def case_html(row)
  links = [
    "<a href=\"#{DASHBOARD}/alerts_list/#{row['alert_id']}\">alert #{row['alert_id']}</a>",
    "<a href=\"#{ENWIKI}/w/index.php?diff=#{row['revision_id']}\">diff</a>",
    ("<a href=\"#{h row['pangram_url']}\">Pangram report</a>" if row['pangram_url']),
    ("<a href=\"#{DASHBOARD}/courses/#{h row['course_slug']}\">course</a>" if row['course_slug'])
  ].compact.join(' · ')
  windows = row['windows'].to_a.map.with_index do |w, i|
    by_ref = w['by_reference'].to_h.map { |k, v| "#{h k}: #{(v * 100).round}%" }.join('; ')
    "<div class=\"window\"><div class=\"meta\">Flagged window #{i + 1}: Pangram #{w['score']}, " \
      "already there #{(w['coverage'].to_f * 100).round}% (#{by_ref})</div>" \
      "<p>#{highlighted(w['text'].to_s, w['covered_ranges'].to_a)}</p></div>"
  end
  flags = []
  flags << 'follow-up says already there' if row['followup_says_already_there']
  flags << "prior alert for page: #{row['prior_alert_for_page']}" if row['prior_alert_for_page']
  flags << 'window mapping approximate' if row['approximate_windows']
  if (base = BASELINE[row['alert_id']])
    flags << "at course start (#{base['course_start'].to_s[0, 10]}): #{base['baseline_coverage'].map { |c| "#{(c * 100).round}%" }.join(', ')} " \
             "already there → #{origin(row)}"
  end
  <<~HTML
    <section class="case #{h row['outcome']}" id="alert-#{row['alert_id']}">
      <h3>#{h row['page_title']} <span class="outcome">#{h row['outcome']}</span></h3>
      <p>#{links}</p>
      <p>#{h row['username']} · #{h row['page_type']} · #{h row['created_at'].to_s[0, 10]} ·
        selected as #{h row['selection']} (#{h row['reasons'].to_a.join(', ')}) ·
        changes #{h row['change_kinds'].to_h.map { |k, v| "#{k}: #{v}" }.join(', ')}</p>
      #{"<p class=\"flags\">#{h flags.join(' · ')}</p>" if flags.any?}
      <p>Compared with: #{row['references'].to_a.map { |ref| reference_link(ref) }.join(', ').then { |s| s.empty? ? 'nothing' : s }}</p>
      #{windows.join}
    </section>
  HTML
end

changed = classified.select { |r| %w[new_type_no_email new_type_with_email].include?(r['outcome']) }
near = classified.select do |r|
  r['outcome'] == 'unchanged' && max_coverage(r) >= NEAR
end
missed_followups = classified.select do |r|
  r['outcome'] == 'unchanged' && r['followup_says_already_there'] && max_coverage(r) < NEAR
end
sample = classified.select { |r| r['selection'] == 'sample' }

summary = []
summary << "<p>Triage: #{triage.size} emailed alerts, " \
           "Classified: #{classified.size} (#{errors.size} errors).</p>"
summary << '<h2>Outcome by selection</h2>' + table(*crosstab(classified, ->(r) { r['selection'] }, ->(r) { r['outcome'] }))
summary << '<h2>Changed cases: was the text there before the course started?</h2>' + table(*crosstab(classified.select { |r| r['outcome'].start_with?('new_type') }, ->(r) { origin(r) }, ->(r) { r['outcome'] }))
summary << '<h2>Outcome by page type (all classified)</h2>' + table(*crosstab(classified, ->(r) { r['page_type'] }, ->(r) { r['outcome'] }))
reasons = classified.flat_map { |r| r['reasons'].to_a.map { |reason| r.merge('reason' => reason) } }
summary << '<h2>Outcome by triage reason (an alert can have several)</h2>' + table(*crosstab(reasons, ->(r) { r['reason'] }, ->(r) { r['outcome'] }))
summary << '<h2>Follow-up says "already there" vs outcome</h2>' + table(*crosstab(classified, ->(r) { r['followup_says_already_there'] ? 'says already there' : 'no such follow-up' }, ->(r) { r['outcome'] }))
summary << "<p>Random sample of non-candidates: #{sample.size}, of which " \
           "#{sample.count { |r| r['outcome'].start_with?('new_type') }} match, " \
           "already included in the total below.</p>"
summary << "<p>Window mapping approximate (extraction changed since the alert): " \
           "#{classified.count { |r| r['approximate_windows'] }}.</p>"

html = <<~HTML
  <!DOCTYPE html>
  <html><head><meta charset="utf-8"><title>AI alerts: pre-existing text, Fall 2026</title>
  <style>
    body { font-family: system-ui, sans-serif; max-width: 70rem; margin: 2rem auto; padding: 0 1rem; line-height: 1.45; }
    table { border-collapse: collapse; margin: .5rem 0 1.5rem; } td, th { border: 1px solid #ccc; padding: .2rem .5rem; text-align: right; }
    td:first-child, th:first-child { text-align: left; }
    .case { border-top: 2px solid #999; padding-top: .5rem; margin-top: 1.5rem; }
    .outcome { font-size: .8em; padding: .1rem .4rem; border-radius: 3px; background: #eee; }
    .new_type_no_email .outcome { background: #dde8ff; } .new_type_with_email .outcome { background: #ffe8c2; }
    .window { border-left: 3px solid #ccc; padding-left: .75rem; margin: .75rem 0; }
    .meta, .flags { font-size: .9em; color: #555; } mark { background: #fff3a0; }
  </style></head><body>
  <h1>AI edit alerts with pre-existing text — Fall 2026</h1>
  <p>Highlighted text was found in a reference (the page before the edit, the assigned article, or a searched article).
  Threshold: a flagged window counts as pre-existing at #{(THRESHOLD * 100).round}% coverage; the report counts a match only when every measurable flagged window does. These counts precede the course-start and prior-alert checks.</p>
  #{summary.join("\n")}
  <h2>Would change outcome (#{changed.size})</h2>
  #{changed.sort_by { |r| [r['outcome'], origin(r), r['alert_id']] }.map { |r| case_html(r) }.join}
  <h2>Near misses: a window #{(NEAR * 100).round}–#{(THRESHOLD * 100).round}%+ but unchanged (#{near.size})</h2>
  #{near.sort_by { |r| -max_coverage(r) }.map { |r| case_html(r) }.join}
  <h2>Follow-up says already there, classifier found little (#{missed_followups.size})</h2>
  #{missed_followups.map { |r| case_html(r) }.join}
  </body></html>
HTML

File.write(File.join(DIR, 'report.html'), html)
puts "wrote #{File.join(DIR, 'report.html')}: #{changed.size} changed, #{near.size} near, " \
     "#{missed_followups.size} follow-up misses"
