# frozen_string_literal: true

require 'mediawiki_api'
require 'json'
require_dependency "#{Rails.root}/lib/article_rating_extractor.rb"
require_dependency "#{Rails.root}/lib/errors/api_error_handling"

#= This class is for getting data directly from the MediaWiki API.
class WikiApi
  include ApiErrorHandling

  def initialize(wiki = nil, update_service = nil)
    wiki ||= Wiki.default_wiki
    @api_url = wiki.api_url
    @update_service = update_service
  end

  ################
  # Entry points #
  ################

  # General entry point for making arbitrary queries of a MediaWiki wiki's API.
  # An optional block can be passed to intercept errors: if the block returns
  # truthy for a given exception, the exception bubbles up to the caller
  # without retry or Sentry logging. Otherwise the default retry/log/return-nil
  # behavior applies.
  def query(query_parameters, &caller_handles)
    http_method = query_parameters[:http_method] || :get
    mediawiki('query', query_parameters.merge(http_method:), &caller_handles)
  end

  # Entry point for arbitrary API actions not covered by a named method
  # (e.g. 'parse', 'compare'), routed through the same retry/backoff and error
  # logging as #query — so 429 rate-limits and transient transport errors are
  # retried (honoring Retry-After) instead of raised. An optional block can
  # intercept errors (see #query). Returns the API response, or nil once retries
  # are exhausted.
  def action(action_name, params, &caller_handles)
    mediawiki(:action, action_name, params, &caller_handles)
  end

  def meta(type, params = {})
    @mediawiki = api_client
    @mediawiki.meta(type, params)
  end

  # Returns nil if it cannot get any info from the wiki, but returns
  # empty string if it's a 404 because the page is a redlink.
  def get_page_content(page_title)
    response = mediawiki('get_wikitext', page_title)
    case response&.status
    when 200
      response.body.force_encoding('UTF-8')
    when 404
      ''
    else
      raise PageFetchError.new(page_title, response&.status)
    end
  end

  def get_user_id(username)
    info = get_user_info(username)
    return unless info
    info['userid']
  end

  def get_user_info(username)
    user_query = { list: 'users',
                   ususers: username,
                   usprop: 'centralids|registration' }
    user_data = mediawiki('query', user_query)
    return unless user_data&.data&.dig('users')&.any?
    user_data.data['users'][0]
  end

  def redirect?(page_title)
    response = get_page_info([page_title])
    return false if response.nil?
    redirect = response['pages']&.values&.dig(0, 'redirect')
    redirect ? true : false
  end

  def get_page_info(titles)
    query_params = { prop: 'info',
                     titles: }
    response = query(query_params)
    response&.status == 200 ? response.data : nil
  end

  # Returns the title and namespace of the page, following a redirect from the
  # given title, if the user has edited it (since the given time, if any), or
  # nil otherwise.
  def page_edited_by(username, title, since: nil)
    query_params = { prop: 'revisions',
                     titles: title,
                     redirects: 'true',
                     rvprop: 'user',
                     rvlimit: 1,
                     rvuser: username }
    # Revisions are listed newest first, so rvend is the oldest one included.
    query_params[:rvend] = since.utc.iso8601 if since
    page = query(query_params)&.data&.dig('pages')&.values&.first
    return unless page&.dig('revisions').present?
    { title: page['title'], namespace: page['ns'] }
  end

  # Returns the title of the page the given revision belongs to, or of the page
  # with the given id, or nil if there is no such revision or page.
  def page_title(revision_id: nil, page_id: nil)
    query_params = revision_id ? { revids: revision_id } : { pageids: page_id }
    query(query_params)&.data&.dig('pages')&.values&.first&.dig('title')
  end

  def get_article_rating(titles)
    titles = [titles] unless titles.is_a?(Array)
    titles = titles.sort_by(&:downcase)

    query_parameters = { titles:,
                         prop: 'pageassessments',
                         redirects: 'true' }
    response = fetch_all(query_parameters)
    pages = response['pages']
    ArticleRatingExtractor.new(pages).ratings
  end

  ###################
  # Private methods #
  ###################
  private

  def fetch_all(query)
    @query = query
    @data = {}
    until @continue == 'done'
      @query.merge! @continue unless @continue.nil?
      response = mediawiki('query', @query)
      return @data unless response # fall back gracefully if the query fails
      @data.deep_merge! response.data
      # The 'continue' value is nil if the batch is complete
      @continue = response['continue'] || 'done'
    end

    @data
  end

  def mediawiki(action, *args, &caller_handles)
    tries ||= 3
    @mediawiki = api_client
    @mediawiki.send(action, *args)
  rescue StandardError => e
    raise if caller_handles&.call(e)
    tries -= 1
    if too_many_requests?(e)
      @update_service&.record_too_many_requests
      sleep retry_delay_for(e)
    end
    retry unless tries.zero?
    log_error(e, update_service: @update_service, sentry_extra: sentry_extra(e, action, args),
              sentry_tags: rate_limit_sentry_tags(e))
    return nil
  end

  # Exact-phrase searches can contain excerpts from a flagged revision.
  def sentry_extra(error, action, args)
    query = args.map { |arg| arg.is_a?(Hash) ? arg.except(:srsearch, 'srsearch') : arg }
    { action:, query:, api_url: @api_url, retry_after: retry_after_seconds(error) }.compact
  end

  def rate_limit_sentry_tags(error)
    return unless too_many_requests?(error)
    { http_status: 429, host: URI(@api_url).host }
  end

  # Per Wikimedia's rate-limit policy: honor Retry-After when present, else
  # back off ≥5 s. https://www.mediawiki.org/wiki/Wikimedia_APIs/Rate_limits
  DEFAULT_RETRY_AFTER_SECONDS = 5
  # Cap to prevent a misbehaving server from hanging a worker for hours.
  MAX_RETRY_AFTER_SECONDS = 60

  def retry_delay_for(error)
    seconds = retry_after_seconds(error) || DEFAULT_RETRY_AFTER_SECONDS
    seconds.clamp(0, MAX_RETRY_AFTER_SECONDS)
  end

  # Returns the integer seconds requested by the server's Retry-After header,
  # or nil if the header is absent / unparseable / the error's response object
  # doesn't expose headers (e.g. MediawikiApi::ApiError wraps a Response that
  # delegates only :status and :success?, not :headers).
  # Wikimedia uses delay-seconds; HTTP-date form (RFC 7231) is not parsed.
  def retry_after_seconds(error)
    response = error.try(:response)
    return nil unless response.respond_to?(:headers)
    raw = response.headers['Retry-After']
    Integer(raw) if raw.present?
  rescue ArgumentError, TypeError
    nil
  end

  def api_client
    MediawikiApi::Client.new @api_url
  end

  def too_many_requests?(e)
    return false unless e.instance_of?(MediawikiApi::HttpError)
    e.status == 429
  end

  class PageFetchError < StandardError
    attr_reader :status

    def initialize(page, status)
      @status = status
      message = "Failed to fetch content for #{page} with response status: #{status.inspect}"
      super(message)
    end
  end

  TYPICAL_ERRORS = [Faraday::TimeoutError,
                    Faraday::ConnectionFailed,
                    MediawikiApi::HttpError,
                    MediawikiApi::ApiError].freeze
end
