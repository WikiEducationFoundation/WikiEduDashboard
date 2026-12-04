# frozen_string_literal: true

require_dependency "#{Rails.root}/app/services/summarize_detector_comparison"
require_dependency "#{Rails.root}/app/services/collect_detector_comparison_scores"

# The short-text dataset of the detector comparison page, for finding where
# detectors stop being reliable on short texts: pre-ChatGPT student edits of one
# sentence to a few paragraphs, each paired with an AI edit of the same article
# that does what the student's edit did (added text, or changed existing text),
# with every detector's verdict and scores. Pairs listed in EXCLUSIONS_FILE are
# left out whole. Built when PublishDetectorComparison publishes the page's data.
class SummarizeShortTexts
  STUDENT_SAMPLE = 'short_student_edits_2026_12'
  AI_SAMPLE = 'short_ai_edits_2026_12'
  SAMPLES = [STUDENT_SAMPLE, AI_SAMPLE].freeze
  EXCLUSIONS_FILE = Rails.root.join('config/detector_comparison/short_text_exclusions.yml')
  UNIT_COLUMNS = %i[id sample_name url word_count text_sha256 rev_id factors metadata].freeze

  attr_reader :result

  # Student revision ids of the pairs left out, by reason.
  def self.exclusions
    YAML.safe_load_file(EXCLUSIONS_FILE).transform_values { |ids| ids.map(&:to_i) }
  end

  # How many pairs each reason leaves out. A pair listed under more than one reason counts
  # under the first, so the counts add up to the pairs left out.
  def self.exclusion_counts
    counted = Set.new
    exclusions.transform_values { |ids| ids.count { |id| counted.add?(id) } }
  end

  # The student edit a unit is paired with: its own revision, or its partner's.
  def self.pair_of(unit)
    unit.sample_name == STUDENT_SAMPLE ? unit.rev_id : unit.factors['pair_rev_id'].to_i
  end

  def self.units
    excluded = exclusions.values.flatten.to_set
    AiDetectionSample.where(sample_name: SAMPLES).select(UNIT_COLUMNS)
                     .includes(:revision_ai_scores).order(:id).to_a
                     .reject { |unit| excluded.include?(pair_of(unit)) }
  end

  def initialize
    @result = build
  end

  private

  def build
    units = self.class.units
    scores = CollectDetectorComparisonScores.new(units).result
    pairs = units.group_by { |unit| self.class.pair_of(unit) }
    { units: units.map { |unit| unit_row(unit, scores[unit.id], pairs) },
      samples: SAMPLES, excluded: self.class.exclusion_counts,
      generated_at: Time.zone.now }
  end

  # Each text points to the other text of its pair, if the pair has one.
  def unit_row(unit, scores, pairs)
    partner = pairs[self.class.pair_of(unit)].find { |other| other.id != unit.id }
    { id: unit.id, side: unit.sample_name == STUDENT_SAMPLE ? 'student' : 'ai',
      url: unit.url, words: unit.word_count, title: unit.metadata['title'],
      partner_id: partner&.id, scores: score_rows(scores) }
      .merge(unit.factors.slice('band', 'edit_type', 'model').symbolize_keys)
  end

  def score_rows(scores)
    scores.to_h { |score| [score.check_type, SummarizeDetectorComparison.score_row(score)] }
          .compact
  end
end
