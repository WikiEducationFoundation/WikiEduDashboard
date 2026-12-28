# frozen_string_literal: true

# Exercise the Article Viewer's WhoColor endpoint. ProcessHealthMiddleware records
# exceptions for /admin/health, and the next scheduled check tests for recovery.
class WikiWhoHealthCheckWorker
  include Sidekiq::Worker
  sidekiq_options queue: 'default', retry: false

  # A short revision of Nancy Tuana with visible text by Ragesoss.
  # Pin the revision so later edits can't remove the text we're checking.
  REVISION_ID = 743_260_088
  EDITOR_ID = '319203'
  API = JSON.parse(Rails.root.join('config/wikiwho.json').read).freeze
  URL = "#{API.fetch('domain')}/en/#{API.fetch('whoColorPath')}/Nancy%20Tuana/#{REVISION_ID}/"

  def perform
    connection = Faraday.new(request: { open_timeout: 5, timeout: 30 })
    response = connection.get(URL, origin: '*', since: '2016-01-01T00:00:00.000Z')
    raise "WhoColor returned HTTP #{response.status}" unless response.status == 200

    check_authorship(JSON.parse(response.body))
  rescue JSON::ParserError
    raise 'WhoColor returned invalid JSON'
  end

  private

  def check_authorship(data)
    raise 'WhoColor did not report success' unless data.is_a?(Hash) && data['success'] == true
    raise 'WhoColor returned the wrong revision' unless data['rev_id'] == REVISION_ID

    html = data['extended_html']
    span = /<span class="editor-token token-editor-#{EDITOR_ID}"[^>]*>\s*[^<\s]/
    raise 'Missing WhoColor highlights' unless html.is_a?(String) && html.match?(span)
    raise 'Missing WhoColor author tokens' unless author_tokens?(data['tokens'])
  end

  # As in useAuthorshipHighlighting, the sixth field is the editor's MediaWiki ID.
  def author_tokens?(tokens)
    tokens.is_a?(Array) && tokens.any? { |token| token.is_a?(Array) && token[5] == EDITOR_ID }
  end
end
