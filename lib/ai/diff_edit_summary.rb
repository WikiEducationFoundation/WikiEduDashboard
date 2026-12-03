# frozen_string_literal: true

require_dependency "#{Rails.root}/lib/ai/wikitext_prose"

# What kind of edit a diff was, from a WikiApi::DiffWikitextExtractor's changes and
# deletions: for sorting short student edits by type and pairing each with an AI edit of
# the same kind and place.
class DiffEditSummary
  def initialize(extractor)
    @changes = extractor.changes
    @deletions = extractor.deletions
  end

  # 'edit' when the diff changed existing text, within a line or by replacing deleted prose
  # in the same hunk; 'addition' when it only added lines or whole sentences.
  def edit_type
    rewrote = @changes.any? { |change| change[:kind] == :rewritten_line }
    rewrote || replaced_hunks.any? ? 'edit' : 'addition'
  end

  # The existing text the edit changed: rewritten lines, and prose deleted in a hunk that
  # also added lines, in article order.
  def replaced_text
    rewritten = @changes.select { |change| change[:kind] == :rewritten_line }
    replaced = @deletions.select { |deletion| replaced_hunks.include?(deletion[:hunk]) }
    (rewritten + replaced).sort_by { |row| row[:line].to_i }.pluck(:before).join("\n\n")
  end

  # The old revision's line where the first added text goes.
  def first_changed_line
    @changes.first&.dig(:line)
  end

  # How many separate places (diff hunks) the added text went.
  def hunk_count
    @changes.pluck(:hunk).uniq.size
  end

  # Prose words (WikitextProse) the edit wrote, as opposed to existing text a rewritten
  # line brings along. A changed link or reference isn't writing.
  def new_prose_words
    @changes.sum do |change|
      next WikitextProse.words(change[:text]).size unless change[:kind] == :rewritten_line

      WikitextProse.new_word_count(change[:before], change[:text])
    end
  end

  # Share of the added prose that the edit wrote: 1.0 for new lines and inserted
  # sentences, small for a copyedit. nil when the added text has no prose.
  def changed_fraction
    total = @changes.sum { |change| WikitextProse.words(change[:text]).size }
    return if total.zero?

    (new_prose_words.to_f / total).round(3)
  end

  private

  # Hunks where the edit deleted prose and added new lines: a replacement.
  def replaced_hunks
    @replaced_hunks ||= @deletions.select { |deletion| WikitextProse.words(deletion[:before]).any? }
                                  .pluck(:hunk).uniq.select do |hunk|
      @changes.any? { |change| change[:hunk] == hunk && change[:kind] == :new_line }
    end
  end
end
