# Writes one row per short-text unit and detector, for short_texts_2026_12.py. Run on a
# local copy after loading both short samples and their production scores
# (load_core_scores.rb). A failed call gets a row with its error and no verdict; a text a
# detector never received (Originality's 50-word minimum) gets no row.
# rubocop:disable Layout/LineLength
#   bin/rails runner \
#     docs/analytics_scripts/ai_usage_research/detector_comparison/short_texts/export_short_table.rb \
#     ~/detector_short_texts/short_table.csv
# rubocop:enable Layout/LineLength
require 'csv'
require_dependency "#{Rails.root}/lib/ai/detector_summary"

SAMPLES = %w[short_student_edits_2026_12 short_ai_edits_2026_12].freeze
path = File.expand_path(ARGV.first || abort('usage: export_short_table.rb <out.csv>'))
units = AiDetectionSample.where(sample_name: SAMPLES).includes(:revision_ai_scores).to_a

def pair_rev_id(unit)
  unit.sample_name == SAMPLES.first ? unit.rev_id : unit.factors['pair_rev_id'].to_i
end

summary_keys = DetectorSummary::KEYS - %w[check_type report_url]
columns = %w[unit_id sample_name ground_truth pair_rev_id word_count edit_type band human_band
             model tools check_type error flagged] + summary_keys
count = 0
CSV.open(path, 'w') do |csv|
  csv << columns
  units.each do |unit|
    factors = unit.factors || {}
    base = [unit.id, unit.sample_name, unit.ground_truth, pair_rev_id(unit), unit.word_count,
            factors['edit_type'], factors['band'], factors['human_band'], factors['model'],
            factors['tools']]
    unit.revision_ai_scores.each do |score|
      if score.avg_ai_likelihood.nil?
        error = score.details&.dig('error')
        csv << base + [score.check_type, error, nil] + summary_keys.map { nil }
      else
        summary = ExportAiDetectionComparison.summary_for(score)
        flagged = SummarizeDetectorComparison.flagged?(summary['label'])
        csv << base + [score.check_type, nil, flagged] + summary_keys.map { |key| summary[key] }
      end
      count += 1
    end
  end
end
puts "#{units.size} units, #{count} rows -> #{path}"
