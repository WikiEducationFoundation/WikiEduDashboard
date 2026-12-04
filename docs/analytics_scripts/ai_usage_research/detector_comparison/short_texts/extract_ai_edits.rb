# frozen_string_literal: true

# The AI half of the short-text sample, step 2: what the Dashboard would extract from each AI
# edit. Reads the JSON lines that exemplars/generate_short_edits.py --assemble writes (each AI
# edit applied to the parent revision of the student edit it partners), diffs each proposed
# article against that revision with GetProposedEditPlaintext, the same extraction as for the
# student's real edit, and writes one row per edit for BuildAiDetectionSampleFromRows.
# Nothing is saved to Wikipedia. Run on a workstation, from the repository root, with DIR this
# script's directory:
#
#   bin/rails runner $DIR/extract_ai_edits.rb ~/detector_short_texts/ai_edits.jsonl \
#     ~/detector_short_texts/ai_edit_rows.jsonl
#
# Ground truth: ai for an addition, ai_assisted for an edit of a student's paragraph (the
# passage the AI revised was human-written). Each row keeps its partner's revision id, its own
# band, how much of its text the AI wrote, and the prompt and reply. An AI edit is left out, as
# a student's would be, when it wrote under the collector's MIN_CHANGED_FRACTION of its prose
# (a copyedit), or when its text is over the collector's MAX_WORDS, as a student's would be; and
# so is any AI text identical to its partner's: the same text can't be in both halves with
# opposite labels.
require_dependency "#{Rails.root}/lib/ai/prose_sentences"
require_dependency "#{Rails.root}/lib/ai/diff_edit_summary"

class ExtractAiEdits
  GROUND_TRUTH = { 'short_addition' => AiDetectionSample::AI,
                   'short_edit' => AiDetectionSample::AI_ASSISTED }.freeze
  COLLECTOR = BuildAiDetectionSampleFromShortStudentEdits
  BANDS = COLLECTOR::BANDS
  KEPT = %w[vendor tier section new_section requested_sentences requested_words prompt_task
            raw_output reply_wikitext copied_fraction models_used web_searches web_fetches
            tool_version generated_at attempt].freeze

  attr_reader :rows, :skipped

  def initialize(path)
    @wiki = Wiki.get_or_create(language: 'en', project: 'wikipedia')
    @skipped = Hash.new(0)
    @rows = File.readlines(path).filter_map { |line| row(JSON.parse(line)) }
  end

  private

  def row(edit)
    plaintext = GetProposedEditPlaintext.new(edit['from_rev_id'], edit['proposed_wikitext'], @wiki)
    reason = rejection(edit, plaintext)
    return skip(reason) if reason

    sentences = ProseSentences.new(plaintext.plain_text).count
    summary = DiffEditSummary.new(plaintext.diff_extractor)
    unit_attributes(edit, plaintext).merge(factors: factors(edit, sentences),
                                           metadata: metadata(edit, summary, sentences))
  rescue MediawikiApi::ApiError, Faraday::Error => e
    skip("#{e.class}: #{e.message}")
  end

  def unit_attributes(edit, plaintext)
    { text: plaintext.plain_text, ground_truth: GROUND_TRUTH.fetch(edit['condition']),
      provenance: AiDetectionSample::SYNTHETIC, source_text: plaintext.changed_wikitext,
      source_format: AiDetectionSample::WIKITEXT,
      notes: "#{edit['model']} #{edit['condition']} partner of revision #{edit['pair_rev_id']}" }
  end

  def rejection(edit, plaintext)
    return 'no text' if plaintext.plain_text.blank? || plaintext.diff_extractor.nil?
    return 'same as partner' if plaintext.plain_text == edit['partner_text']
    return 'over 300 words' if plaintext.plain_text.split.size > COLLECTOR::MAX_WORDS
    return 'no prose' if ProseSentences.new(plaintext.plain_text).count.zero?

    'copyedit' if edit['condition'] == 'short_edit' &&
                  DiffEditSummary.new(plaintext.diff_extractor).changed_fraction.to_f <
                  COLLECTOR::MIN_CHANGED_FRACTION
  end

  def factors(edit, sentences)
    band = BANDS.find { |_band, range| range.cover?(sentences) }.first
    { 'pair_rev_id' => edit['pair_rev_id'].to_s, 'model' => edit['model'],
      'prompt' => edit['condition'], 'tools' => edit['tools'] == false ? 'none' : 'web',
      'band' => band,
      'sentences' => sentences.to_s, 'human_band' => edit.dig('human_factors', 'band'),
      'edit_type' => edit.dig('human_factors', 'edit_type') }
  end

  def metadata(edit, summary, sentences)
    edit.slice(*KEPT).merge('pair_from_rev_id' => edit['from_rev_id'], 'title' => edit['title'],
                            'observed_edit_type' => summary.edit_type,
                            'hunk_count' => summary.hunk_count,
                            'new_prose_words' => summary.new_prose_words,
                            'changed_fraction' => summary.changed_fraction,
                            'prose_sentences' => sentences)
  end

  def skip(reason)
    @skipped[reason] += 1
    nil
  end
end

if ARGV.size == 2
  extracted = ExtractAiEdits.new(File.expand_path(ARGV[0]))
  File.open(File.expand_path(ARGV[1]), 'w') do |file|
    extracted.rows.each { |row| file.puts row.to_json }
  end
  puts "#{extracted.rows.size} rows written to #{ARGV[1]}; skipped: #{extracted.skipped}"
end
