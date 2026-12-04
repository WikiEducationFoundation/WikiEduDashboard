# frozen_string_literal: true

require 'pragmatic_segmenter'

# The prose sentences of a plaintext, for measuring text length in sentences. Used
# to put short texts into length bands for the detector comparison.
#
# pragmatic_segmenter splits each paragraph, then two repairs:
# - A split before a lowercase letter is joined back.
# - So is a split after an abbreviation when the next part starts with a digit
#   ("The Piano Trio No." + "2 in C major"). "He left the U.S. They returned." and "It
#   ended in 1918. 1919 brought more fighting." stay two sentences.
#
# Then non-prose is dropped:
# - section headings and list or bibliography lines: short lines that don't end a sentence
#   (a closing parenthesis alone doesn't: "Field Guide to Alaska Wildflowers (1989)");
# - wikitext that survived parsing, such as an infobox field ("| alma_mater = ...");
# - fragments: under MIN_WORDS words, or with no all-lowercase word, such as reference
#   fragments ("Baker, Geoffrey.", "Bates, Karen (November 25, 2015)."), maintenance tags
#   ("[citation needed]") and report numbers. "All died." is a sentence;
# - citation lines: a URL or DOI, "Accessed"/"Retrieved", volume(issue), or a closing page
#   range.
#
# These rules came out of reading one-sentence passages cut from the comparison's texts.
class ProseSentences
  MIN_WORDS = 2
  HEADING_MAX_WORDS = 15
  ABBREVIATION = /\b(?:No|Nos|Op|Vol|Vols|pp?|St|Dr|Mr|Mrs|Ms|Jr|Sr|vs|ca?|b|d|fl|al|ed|eds|
                     Fig|Figs|Ch|Gen|Gov|Sen|Rep|Rev|Prof|Mt|Ft|U\.S|e\.g|i\.e)\.\z/x
  SENTENCE_END = /[.!?:;]["”’')\]]*\z/
  WIKITEXT_LINE = /\A(?:[|!{}=]|\[\[)/
  CITATION = %r{https?://|doi\.org|\b(?:Accessed|Retrieved)\b|\b\d+\(\d+\)|
                :\s*\d+\s*[-–]\s*\d+\.?\z}x

  attr_reader :sentences

  def initialize(text)
    @sentences = paragraphs(text).flat_map { |para| prose(repair(segment(para))) }
  end

  def count
    sentences.size
  end

  private

  def paragraphs(text)
    text.to_s.split(/\n+/).map(&:strip).reject(&:empty?)
        .reject { |para| heading?(para) || para.match?(WIKITEXT_LINE) }
  end

  def heading?(paragraph)
    paragraph.split.size < HEADING_MAX_WORDS && !paragraph.match?(SENTENCE_END)
  end

  def segment(paragraph)
    PragmaticSegmenter::Segmenter.new(text: paragraph, language: 'en').segment
                                 .map(&:strip).reject(&:empty?)
  end

  def repair(segments)
    segments.each_with_object([]) do |segment, joined|
      if joined.any? && (segment.match?(/\A[[:lower:]]/) ||
                         (joined.last.match?(ABBREVIATION) && segment.match?(/\A\d/)))
        joined[-1] = "#{joined.last} #{segment}"
      else
        joined << segment
      end
    end
  end

  def prose(segments)
    segments.select do |sentence|
      sentence.split.size >= MIN_WORDS && sentence.match?(/(?:\A|\s)[[:lower:]]{2,}\b/) &&
        !sentence.match?(CITATION)
    end
  end
end
