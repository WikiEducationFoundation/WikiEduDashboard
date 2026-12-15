# frozen_string_literal: true

# How much of a text was already present in one or more reference texts. Used to tell
# whether the AI-flagged part of an edit is the student's own writing or text that
# was already there: on the page before the edit, or in a live article the student
# copied into a sandbox.
#
# A word of the text counts as found when it's inside a run of SHINGLE_WORDS words
# that also appears, in order, in a reference. Words are compared case-insensitively
# with punctuation dropped, so a student's small change (one word swapped, a sentence
# rejoined) only hides the few runs around it, and a short phrase that happens to
# recur ("in the United States") isn't long enough to count.
class PreexistingTextMatcher
  SHINGLE_WORDS = 8
  WORD = /[[:alnum:]]+/

  # Whether text is long enough to have a whole run of words to look for.
  def self.measurable?(text)
    text.to_s.scan(WORD).size >= SHINGLE_WORDS
  end

  # references: { key => text }, e.g. { 'Foo (revision 123)' => '...' }
  def initialize(references)
    @shingles = references.transform_values { |text| shingle_set(words(text)) }
  end

  # The share of text's words found in each reference: { key => fraction }.
  # Empty when the text is too short to have a whole run.
  def coverage_by_reference(text)
    text_words = words(text)
    return {} if text_words.size < SHINGLE_WORDS

    @shingles.transform_values { |set| covered_count(text_words, [set]).fdiv(text_words.size) }
  end

  # The share of text's words found in any reference, counting each word once.
  def coverage(text)
    text_words = words(text)
    return 0.0 if text_words.size < SHINGLE_WORDS

    covered_count(text_words, @shingles.values).fdiv(text_words.size)
  end

  # The character ranges of text whose words were found in any reference, merged
  # where they touch, for highlighting.
  def covered_ranges(text)
    matches = text.to_s.to_enum(:scan, WORD).map { Regexp.last_match }
    return [] if matches.size < SHINGLE_WORDS

    mask = covered_mask(matches.map { |m| m[0].downcase }, @shingles.values)
    matches.zip(mask).each_with_object([]) do |(match, covered), ranges|
      add_range(ranges, text, *match.offset(0)) if covered
    end
  end

  private

  def words(text)
    text.to_s.downcase.scan(WORD)
  end

  # Extends the last range when only spaces and punctuation separate it from this word.
  def add_range(ranges, text, start, finish)
    if ranges.any? && text[ranges.last.end...start].match?(/\A\W*\z/)
      ranges[-1] = (ranges.last.begin...finish)
    else
      ranges << (start...finish)
    end
  end

  def shingle_set(word_list)
    word_list.each_cons(SHINGLE_WORDS).to_set { |run| run.join(' ') }
  end

  def covered_count(text_words, sets)
    covered_mask(text_words, sets).count(true)
  end

  def covered_mask(text_words, sets)
    covered = Array.new(text_words.size, false)
    text_words.each_cons(SHINGLE_WORDS).with_index do |run, start|
      next unless sets.any? { |set| set.include?(run.join(' ')) }

      covered.fill(true, start, SHINGLE_WORDS)
    end
    covered
  end
end
