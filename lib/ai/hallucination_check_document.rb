# frozen_string_literal: true

# Turns a revision's rendered HTML (from GetRevisionHtmlWithCitations) into the
# document GPTZero's hallucination check reads: the prose with its in-text
# citation markers ([1], [a]), then each reference-list entry written out after
# its marker, as a reader of the article sees them. GPTZero pairs claims with
# citations through those markers, so GetRevisionPlaintext, which strips them,
# can't be used.
#
# Tables, figures and images are dropped as GetRevisionPlaintext drops them,
# along with page furniture that isn't the article's prose: the short
# description, hatnotes, the table of contents, navboxes and sister-project
# boxes. A reference cited only in a dropped infobox still appears in the list.
class HallucinationCheckDocument
  attr_reader :text, :reference_count

  REMOVED = 'table, figure, img, style, link, script, .mw-editsection, .mw-cite-backlink, ' \
            '.shortdescription, .hatnote, .toc, #toc, .navbox, .sistersitebox'
  # Each ends a line, so that paragraphs and reference entries don't run together.
  BLOCKS = 'p, li, h1, h2, h3, h4, h5, h6, dt, dd, div, blockquote'

  def initialize(html)
    @doc = Nokogiri::HTML(html.to_s)
    # Read before tables are dropped, so a reference cited only in an infobox
    # keeps the number it has in the article.
    labels = marker_labels
    @doc.css(REMOVED).each(&:remove)
    label_references(labels)
    @text = extract_text
  end

  private

  # The marker text of each citation, keyed by the id of the reference-list
  # entry it links to: { 'cite_note-Smith-1' => '[1]' }.
  def marker_labels
    @doc.css('sup.reference a[href^="#"]').each_with_object({}) do |link, labels|
      labels[link['href'].delete_prefix('#')] ||= link.text.strip
    end
  end

  # Writes each entry's marker at its start. The list numbers are rendered by
  # the <ol>, not as text, so without this the entries would have none.
  def label_references(labels)
    @reference_count = 0
    @doc.css('ol.references').each do |list|
      list.css('> li').each_with_index do |entry, index|
        label = labels[entry['id']] || "[#{index + 1}]"
        entry.prepend_child(Nokogiri::XML::Text.new("#{label} ", @doc))
        @reference_count += 1
      end
    end
  end

  def extract_text
    @doc.css(BLOCKS).each { |node| node.add_next_sibling(Nokogiri::XML::Text.new("\n", @doc)) }
    (@doc.at('body')&.text || '')
      .gsub(/[ \t]+/, ' ')
      .gsub(/ ?\n ?/, "\n")
      .gsub(/\n{3,}/, "\n\n")
      .strip
  end
end
