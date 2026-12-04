# frozen_string_literal: true

# The operator-written part of the detector comparison page: the preamble
# and the curated views of one edition, from config/detector_comparison/YYYY-MM.yml,
# with their Markdown rendered to HTML. Each round of the comparison is an
# edition; the newest is the default and older ones are kept, so the page's
# conclusions can be compared over time. Read on each request, so edits show up
# on deploy without publishing the comparison data again.
class RenderDetectorComparisonIntro
  class UnknownEdition < StandardError; end
  class UnknownOption < StandardError; end

  CONTENT_DIR = Rails.root.join('config/detector_comparison')
  EDITION_FORMAT = /\A\d{4}-\d{2}\z/
  # The table a view's selection applies to: 'topics', 'known_human' or 'short_texts'.
  DEFAULT_DATASET = 'topics'
  # A link in a view's description to one of its options: [text](option:name).
  OPTION_LINK = /href="option:([^"]*)"/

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

  # A view opens its dataset with its selection. Its options are further named selections,
  # each on the view's dataset unless it names its own, that its description links to.
  def view_row(view)
    dataset = view['dataset'] || DEFAULT_DATASET
    options = (view['options'] || {}).to_h do |name, option|
      [name, { dataset: option['dataset'] || dataset, selection: option['selection'] || {} }]
    end
    description_html = render(view['description'])
    check_option_links(view['key'], description_html, options)
    { key: view['key'], title: view['title'], description_html:, dataset:,
      selection: view['selection'] || {}, options: }
  end

  def check_option_links(key, html, options)
    html.scan(OPTION_LINK).flatten.each do |name|
      next if options.key?(name)
      raise UnknownOption, "view #{key.inspect} links to option #{name.inspect}, " \
                           "which it does not define"
    end
  end

  def render(text)
    text.present? ? @markdown.render(text) : ''
  end
end
