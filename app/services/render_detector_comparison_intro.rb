# frozen_string_literal: true

# The operator-written part of the detector comparison page: the preamble
# and the curated views of one edition, from config/detector_comparison/YYYY-MM.yml,
# with their Markdown rendered to HTML. Each round of the comparison is an
# edition; the newest is the default and older ones are kept, so the page's
# conclusions can be compared over time. Read on each request, so edits show up
# on deploy without publishing the comparison data again.
class RenderDetectorComparisonIntro
  class UnknownEdition < StandardError; end

  CONTENT_DIR = Rails.root.join('config/detector_comparison')
  EDITION_FORMAT = /\A\d{4}-\d{2}\z/
  # The table a view's selection applies to: 'topics' or 'known_human'.
  DEFAULT_DATASET = 'topics'

  attr_reader :result

  # Edition keys (YYYY-MM), newest first.
  def self.editions(dir: CONTENT_DIR)
    Dir.glob(File.join(dir, '*.yml')).map { |file| File.basename(file, '.yml') }
       .grep(EDITION_FORMAT).sort.reverse
  end

  # An edition's display name, such as "October 2026".
  def self.label(edition)
    Date.strptime(edition, '%Y-%m').strftime('%B %Y')
  end

  def initialize(edition: nil, dir: CONTENT_DIR)
    editions = self.class.editions(dir:)
    edition ||= editions.first
    raise UnknownEdition, "no detector comparison edition #{edition.inspect}" unless
      editions.include?(edition)

    content = YAML.safe_load_file(File.join(dir, "#{edition}.yml"))
    # hard_wrap: a line break inside a paragraph is kept, as in the preamble's signature.
    @markdown = Redcarpet::Markdown.new(Redcarpet::Render::HTML.new(escape_html: true,
                                                                    hard_wrap: true),
                                        tables: true, autolink: true)
    @result = { edition:, latest: edition == editions.first,
                editions: editions.map { |key| { key:, label: self.class.label(key) } },
                preamble_html: render(content['preamble']),
                views: Array(content['views']).map { |view| view_row(view) } }
  end

  private

  def view_row(view)
    { key: view['key'], title: view['title'], description_html: render(view['description']),
      dataset: view['dataset'] || DEFAULT_DATASET, selection: view['selection'] || {} }
  end

  def render(text)
    text.present? ? @markdown.render(text) : ''
  end
end
