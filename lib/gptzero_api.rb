# frozen_string_literal: true

# Requests to the GPTZero AI text detection API.
#
# API docs: https://docs.gptzero.me/api-reference/. Verified against the live API on
# 2026-11-30:
# - POST /v2/predict/text is synchronous and takes { document, version }. The response's
#   top-level `version` names the model that scored the text.
# - English text gets the requested version. Other languages are rerouted to the
#   multilingual model (e.g. 2026-11-25-multilingual) whatever version is requested.
# - Texts must be 1 to 150,000 characters. There is no other minimum length.
# - Usage is billed per word, by whitespace-separated words, so one credit per word of
#   AiDetectionSample#word_count. Refused requests are not charged.
# - GET /v3/usage-stats reports `credits_left`.
# - Errors come back as { "error": "..." }. An unknown key gets a 403.
# - Cloudflare refuses some generic client user agents, so every request names the
#   Dashboard.
# - POST /v2/hallucination-check/text takes { document } and holds the connection open
#   until the check finishes, which can take several minutes. It is billed at 4 credits
#   per word plus 400 per reference. A check that fails once the response has started
#   comes back as HTTP 200 with { error, status, code } as the body. Verified on
#   2026-12-01: a 38-word text with one reference took about a minute and cost exactly
#   552 credits. The response's `version` was 2, and citation, claim and source ids
#   start at 0.
class GptzeroApi
  class Error < StandardError; end

  # The API answered with a non-success HTTP status.
  class RequestError < Error
    attr_reader :status

    def initialize(status, body)
      @status = status
      super("GPTZero API returned HTTP #{status}: #{body.to_s[0, 200]}")
    end
  end

  # The API answered with a different model than the client was pinned to.
  class ModelMismatch < Error; end

  # The text was detected as non-English and scored with the multilingual model
  # instead of the pinned one. This is per text, not a change of model, so it fails
  # that text without stopping a comparison run.
  class LanguageRerouted < Error; end

  attr_reader :result, :version

  API_URL = 'https://api.gptzero.me'
  OPEN_TIMEOUT = 5 # seconds to establish a connection
  REQUEST_TIMEOUT = 120 # seconds per request; texts run to tens of thousands of characters
  HALLUCINATION_CHECK_TIMEOUT = 900 # seconds; a check looks up every cited source

  def self.model_5_0b
    new(version: '2026-11-04-base')
  end

  # Credits left on the account; one credit scores one word.
  def self.credit_balance
    response = connection.get('v3/usage-stats')
    raise RequestError.new(response.status, response.body) unless response.success?

    JSON.parse(response.body).dig('data', 'credits_left')
  end

  # Checks the citations and claims in one document and returns the parsed result.
  # Raises RequestError when GPTZero refuses the check, including a refusal that
  # arrives after the response has started.
  def self.hallucination_check(text)
    response = connection(timeout: HALLUCINATION_CHECK_TIMEOUT)
               .post('v2/hallucination-check/text') do |req|
      req.body = { document: text }.to_json
    end
    raise RequestError.new(response.status, response.body) unless response.success?

    result = JSON.parse(response.body)
    raise RequestError.new(result['status'], response.body) if result['error']
    result
  end

  def self.connection(timeout: REQUEST_TIMEOUT)
    Faraday.new(url: "#{API_URL}/",
                headers: { 'Content-Type' => 'application/json',
                           'Accept' => 'application/json',
                           'x-api-key' => ENV['gpt_zero_api_key'].to_s,
                           'User-Agent' => "#{ENV['dashboard_url']} #{Rails.env}" },
                request: { open_timeout: OPEN_TIMEOUT, timeout: })
  end

  def initialize(version:)
    @version = version
  end

  # Returns the parsed response for one text. Raises a GptzeroApi::Error
  # subclass when the API refuses the request or answers with another model.
  # The result is kept in a local variable because one client is shared by every
  # thread of a process (AiDetector memoizes it).
  def inference(text)
    response = connection.post('v2/predict/text') do |req|
      req.body = { document: text, version: @version }.to_json
    end
    raise RequestError.new(response.status, response.body) unless response.success?

    result = JSON.parse(response.body)
    verify_version!(result)
    @result = result
  end

  private

  def connection
    @connection ||= self.class.connection
  end

  def verify_version!(result)
    actual = result['version']
    return if actual == @version

    language = result.dig('documents', 0, 'language')
    if actual.to_s.end_with?('-multilingual') && language != 'en'
      raise LanguageRerouted, "GPTZero scored this #{language.inspect} text with #{actual}"
    end

    raise ModelMismatch, "expected GPTZero #{@version} but the API answered as #{actual.inspect}"
  end
end
