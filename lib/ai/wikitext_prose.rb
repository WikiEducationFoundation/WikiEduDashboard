# frozen_string_literal: true

# The prose words of a piece of wikitext, roughly as a reader would see them: references,
# templates, files, categories, headings, table and infobox lines, markup and URLs are
# dropped, and links keep their visible text. Used to measure how much prose an edit
# wrote, which wikitext length can't: a wikilink or reference change is wikitext, not prose.
module WikitextProse
  REF = %r{<ref[^>]*/>|<ref[^>]*>.*?</ref>}m
  TEMPLATE = /\{\{[^{}]*\}\}/m
  FILE_LINK = /\[\[(?:File|Image|Category):(?:[^\[\]]|\[\[[^\]]*\]\])*\]\]/i
  NON_PROSE_LINE = /^\s*(?:=+.*=+|[|!{}].*)\s*$/
  WORD = /[[:alnum:]][[:alnum:]'’-]*/

  module_function

  def words(wikitext)
    text = wikitext.to_s.gsub(REF, ' ')
    5.times { text = text.gsub(TEMPLATE, ' ') } # templates nest
    text = text.gsub(FILE_LINK, ' ').gsub(NON_PROSE_LINE, ' ')
               .gsub(/\[\[(?:[^\]|]*\|)?([^\]]*)\]\]/, '\1') # [[target|label]] -> label
               .gsub(%r{\[https?://\S+\s*([^\]]*)\]}, '\1')   # [url label] -> label
               .gsub(%r{https?://\S+}, ' ').gsub(/'{2,}/, '').gsub(/<[^>]+>/, ' ')
    text.scan(WORD)
  end

  # How many words of after's prose are new: not part of the longest common subsequence
  # of before's and after's words.
  def new_word_count(before, after)
    old_words = words(before)
    new_words = words(after)
    new_words.size - common_length(old_words, new_words)
  end

  def common_length(first, second)
    previous = Array.new(second.size + 1, 0)
    first.each do |word|
      current = [0]
      second.each_with_index do |other, index|
        current << (word == other ? previous[index] + 1 : [previous[index + 1], current[index]].max)
      end
      previous = current
    end
    previous.last
  end
end
