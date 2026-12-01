# frozen_string_literal: true

# Truncation ladder for the short-text round: passages of 1 to 13 consecutive sentences cut
# from texts the core comparison already scored, so each detector's false positives and
# misses can be read against length. Runs on a workstation whose database holds the core
# samples' units, from the repository root, with DIR this script's directory
# (docs/analytics_scripts/ai_usage_research/detector_comparison/short_texts):
#
#   bin/rails runner $DIR/build_truncation_ladder.rb \
#     ~/detector_results_2026-11/core_table.csv ~/detector_short_texts/ladder_rows.jsonl
#
# The core table (analysis/export_core_table.rb) says which texts are in the core set and
# what each one is. The output has one JSON row per passage, for
# BuildAiDetectionSampleFromRows with a min_text_length low enough to keep one sentence.
#
# Bases: HUMAN_BASES known-human texts at random; AI_BASES_PER_MODEL texts from each current
# model, split between simple and complex prompts. A base needs LONGEST_RUNG sentences after
# its first. Its passages all start at the same random sentence, never the first, and nest:
# the 2-sentence passage is the 1-sentence one plus the next sentence. Never the first, so
# AI passages don't open with a lead's definition ("X is a ...") when human additions rarely
# do; the start's relative position is kept for checking position effects.
#
# Sentences: pragmatic_segmenter, one paragraph at a time, then two repairs. A split after
# an abbreviation ("The Piano Trio No." + "2 in C major ...") or before a lowercase or digit
# start is joined back. Segments under MIN_SENTENCE_WORDS words are dropped as non-prose:
# reference fragments ("Baker, Geoffrey."), maintenance tags ("[citation needed]"),
# report numbers. So are citation lines, which human texts carry over from reference
# lists: a URL or DOI, "Accessed"/"Retrieved", a parenthesized year followed by a colon or
# period, volume(issue), or a closing page range. Section headings (short lines without
# closing punctuation) are dropped.
require 'csv'
require 'json'
require 'pragmatic_segmenter'

class BuildTruncationLadder
  RUNGS = [1, 2, 3, 4, 6, 9, 13].freeze
  LONGEST_RUNG = RUNGS.max
  SEED = 20261201
  HUMAN_BASES = 200
  AI_BASES_PER_MODEL = 25
  CURRENT_MODELS = %w[claude-sonnet-5-5 claude-fable-5-1 gpt-5.6-luna gpt-6-astra
                      gemini-3.6-flash gemini-3.1-pro-preview].freeze
  COMPLEX_PROMPTS = %w[assignment assignment_web chatgpt_prompt_web].freeze
  AI_GROUPS = %w[base_prompts other_strategies].freeze
  HEADING_MAX_WORDS = 15
  MIN_SENTENCE_WORDS = 5
  CITATION = %r{https?://|doi\.org|\b(?:Accessed|Retrieved)\b|\([^()]*\b\d{4}[a-z]?\)[.:]|
                \b\d+\(\d+\)|:\s*\d+\s*[-–]\s*\d+\.?\z}x
  ABBREVIATION = /\b(?:No|Nos|Op|Vol|Vols|pp?|St|Dr|Mr|Mrs|Ms|Jr|Sr|vs|ca?|b|d|fl|al|ed|eds|
                     Fig|Figs|Ch|Gen|Gov|Sen|Rep|Rev|Prof|Mt|Ft|U\.S|e\.g|i\.e)\.\z/x

  attr_reader :rows

  def initialize(core_table_path)
    @rng = Random.new(SEED)
    @core = load_core(core_table_path)
    @rows = bases.flat_map { |base| passages(base) }
  end

  private

  # One entry per core text: sha => the core table's description of it.
  def load_core(path)
    CSV.foreach(path, headers: true).each_with_object({}) do |row, core|
      core[row['text_sha256']] ||= row.to_h.slice('group', 'model', 'condition', 'topic')
    end
  end

  def bases
    candidates = AiDetectionSample.where(text_sha256: @core.keys).order(:id)
                                  .uniq(&:text_sha256)
                                  .map { |unit| base_for(unit) }
                                  .select { |base| base[:sentences].size > LONGEST_RUNG }
    human_bases(candidates) + ai_bases(candidates)
  end

  def base_for(unit)
    { unit:, core: @core[unit.text_sha256], sentences: sentences(unit.plain_text) }
  end

  def human_bases(candidates)
    candidates.select { |base| base[:core]['group'] == 'known_human' }
              .shuffle(random: @rng).first(HUMAN_BASES)
  end

  # Per model, half the bases from complex prompts and half from simple ones (the odd one
  # goes to complex, where misses were in the core set).
  def ai_bases(candidates)
    ai = candidates.select { |base| AI_GROUPS.include?(base[:core]['group']) }
    CURRENT_MODELS.flat_map do |model|
      mine = ai.select { |base| base[:core]['model'] == model }
      complex, simple = mine.partition { |base| complex?(base) }
      n_complex = (AI_BASES_PER_MODEL / 2.0).ceil
      complex.shuffle(random: @rng).first(n_complex) +
        simple.shuffle(random: @rng).first(AI_BASES_PER_MODEL - n_complex)
    end
  end

  def complex?(base)
    COMPLEX_PROMPTS.include?(base[:core]['condition'])
  end

  # [paragraph index, sentence] pairs, headings and non-prose dropped.
  def sentences(text)
    text.to_s.split(/\n+/).map(&:strip).reject(&:empty?).reject { |para| heading?(para) }
        .each_with_index.flat_map do |para, index|
          segments = PragmaticSegmenter::Segmenter.new(text: para, language: 'en').segment
          repair(segments.map(&:strip).reject(&:empty?))
            .select { |sentence| prose?(sentence) }
            .map { |sentence| [index, sentence] }
        end
  end

  def prose?(sentence)
    sentence.split.size >= MIN_SENTENCE_WORDS && !sentence.match?(CITATION)
  end

  # Joins a segment to the one before it when the split came after an abbreviation or the
  # segment starts with a lowercase letter or digit.
  def repair(segments)
    segments.each_with_object([]) do |segment, joined|
      if joined.any? && (joined.last.match?(ABBREVIATION) || segment.match?(/\A[[:lower:]\d]/))
        joined[-1] = "#{joined.last} #{segment}"
      else
        joined << segment
      end
    end
  end

  def heading?(paragraph)
    paragraph.split.size < HEADING_MAX_WORDS && !paragraph.match?(/[.!?:;"”')\]]\z/)
  end

  def passages(base)
    start = @rng.rand(1..(base[:sentences].size - LONGEST_RUNG))
    RUNGS.map { |count| row(base, start, count) }
  end

  def row(base, start, count)
    unit = base[:unit]
    core = base[:core]
    human = core['group'] == 'known_human'
    { text: join(base[:sentences][start, count]),
      ground_truth: unit.ground_truth,
      provenance: unit.provenance,
      notes: "Sentences #{start + 1}-#{start + count} of #{base[:sentences].size} " \
             "from unit #{unit.text_sha256[0, 12]}",
      factors: factors(core, count, human),
      metadata: metadata(base, start) }
  end

  def metadata(base, start)
    unit = base[:unit]
    total = base[:sentences].size
    { 'base_text_sha256' => unit.text_sha256, 'base_unit_id' => unit.id,
      'base_word_count' => unit.word_count, 'start_sentence' => start + 1,
      'base_sentences' => total, 'start_fraction' => (start.to_f / total).round(3) }
  end

  def factors(core, count, human)
    factors = { 'ladder' => 'truncation', 'sentences' => count.to_s,
                'source_group' => core['group'] }
    return factors if human

    complexity = COMPLEX_PROMPTS.include?(core['condition']) ? 'complex' : 'simple'
    factors.merge('model' => core['model'], 'prompt' => core['condition'],
                  'topic' => core['topic'], 'prompt_complexity' => complexity)
  end

  # Sentences of one paragraph joined by a space, paragraphs by a blank line.
  def join(sentences)
    sentences.chunk_while { |a, b| a.first == b.first }
             .map { |para| para.map(&:last).join(' ') }
             .join("\n\n")
  end
end

if ARGV.any?
  core_table, out = ARGV
  abort 'usage: bin/rails runner build_truncation_ladder.rb CORE_TABLE.csv OUT.jsonl' unless out
  ladder = BuildTruncationLadder.new(File.expand_path(core_table))
  FileUtils.mkdir_p(File.dirname(File.expand_path(out)))
  File.open(File.expand_path(out), 'w') { |file| ladder.rows.each { |row| file.puts row.to_json } }
  puts "#{ladder.rows.size} passages written to #{out}"
end
