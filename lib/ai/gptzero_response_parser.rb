# frozen_string_literal: true

require_dependency "#{Rails.root}/lib/ai/detector_summary"

# Reads a GPTZero /v2/predict/text response for one text. The response has the
# model version and a list of documents; a single-text request has one:
#   predicted_class            'human', 'mixed' or 'ai'
#   class_probabilities        { human, ai, mixed } for the whole text
#   completely_generated_prob  0–1, probability the whole text is AI-generated
#   confidence_category        'high', 'medium' or 'low'
#   subclass                   for AI texts, { ai: { predicted_class: 'pure_ai' or
#                              'ai_paraphrased', class_probabilities } }
#   sentences                  [{ sentence, generated_prob, class_probabilities:
#                              { human, ai, paraphrased }, highlight_sentence_for_ai }]
#   paragraphs                 [{ start_sentence_index, num_sentences, completely_generated_prob }]
#   inputText                  the submitted text
# Stored responses replace sentences and paragraphs with sentence_scores and
# paragraph_scores (see #clean_result).
# GPTZero scores sentences, which appear here as windows. class_probabilities are
# probabilities of each class, not shares of the text, so the summary's fraction_*
# fields stay empty.
class GptzeroResponseParser
  include DetectorSummary

  # Verdicts in the spelling the rest of the comparison uses. Classes GPTZero
  # adds later pass through unchanged, so they still count as detections.
  LABELS = { 'human' => 'Human', 'mixed' => 'Mixed', 'ai' => 'AI' }.freeze
  # Enough to keep near-zero scores on human texts in order, as thresholds at a low
  # false-positive rate need.
  SIGNIFICANT_DIGITS = 6
  # Thresholds that are the same for every response, a copy of class_probabilities,
  # and an empty object.
  CONSTANT_FIELDS = %w[confidence_thresholds_raw confidence_scores_raw writing_stats].freeze

  def initialize(version, response)
    @version = version
    @response = response
  end

  def document
    @response['documents'].first
  end

  def model_version
    @response['version']
  end

  def label
    raw = document['predicted_class']
    LABELS.fetch(raw.to_s, raw)
  end

  # GPTZero's probability that the whole text is AI-generated.
  def document_score
    document['completely_generated_prob']
  end

  def max_ai_likelihood
    window_scores.max
  end

  # Method for compatibility with Pangram, as for Originality: the whole-text figure.
  def average_ai_likelihood
    document_score
  end

  def mean_window_score
    return if window_scores.empty?

    window_scores.sum.fdiv(window_scores.count)
  end

  # Per-sentence scores as parallel arrays. A live response lists sentences; a
  # stored one keeps only these arrays (see #clean_result).
  def sentence_scores
    @sentence_scores ||= document['sentence_scores'] || compact_sentences(document)
  end

  def window_scores
    sentence_scores['generated_prob']
  end

  # Probability per sentence that it is AI text passed through a paraphraser or
  # humanizer, GPTZero's nearest equivalent to Pangram's humanizer score.
  def paraphrased_scores
    sentence_scores['paraphrased'].compact
  end

  # Removes the submitted text, sentence texts and constant or duplicate fields
  # before storage, and stores sentence and paragraph scores as parallel arrays
  # rounded to SIGNIFICANT_DIGITS. A full response takes about 490 bytes per
  # sentence, which overflows the 64 KB details column at about 2,800 words.
  # Does not modify the original response.
  def clean_result
    result = @response.deep_dup
    result['documents'] = result['documents'].map do |doc|
      doc.except('inputText', 'sentences', 'paragraphs', *CONSTANT_FIELDS)
         .merge('sentence_scores' => doc['sentence_scores'] || compact_sentences(doc),
                'paragraph_scores' => doc['paragraph_scores'] || compact_paragraphs(doc))
    end
    result
  end

  private

  def compact_sentences(doc)
    sentences = Array(doc['sentences'])
    { 'generated_prob' => sentences.map { |sentence| significant(sentence['generated_prob']) },
      'paraphrased' => sentences.map do |sentence|
        significant(sentence.dig('class_probabilities', 'paraphrased'))
      end,
      'highlight_sentence_for_ai' => sentences.pluck('highlight_sentence_for_ai') }
  end

  # Paragraphs as consecutive runs of sentences: start_sentence_index is the
  # running total of num_sentences, so only the counts are kept.
  def compact_paragraphs(doc)
    paragraphs = Array(doc['paragraphs'])
    { 'num_sentences' => paragraphs.pluck('num_sentences'),
      'completely_generated_prob' => paragraphs.map do |paragraph|
        significant(paragraph['completely_generated_prob'])
      end }
  end

  def significant(value)
    return value unless value.is_a?(Float) && value.nonzero?

    value.round(SIGNIFICANT_DIGITS - 1 - Math.log10(value.abs).floor)
  end

  def summary_values
    { 'check_type' => @version, 'vendor' => 'gptzero', 'model_version' => model_version,
      'label' => label, 'document_score' => document_score,
      'max_score' => max_ai_likelihood, 'mean_window_score' => mean_window_score,
      'window_count' => window_scores.count,
      'windows_above_0_5' => window_scores.count { |score| score > 0.5 },
      'windows_above_0_9' => window_scores.count { |score| score > 0.9 },
      'humanized_window_count' => paraphrased_scores.count { |score| score > 0.5 },
      'max_humanizer_score' => paraphrased_scores.max }
  end
end
