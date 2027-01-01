# frozen_string_literal: true

require 'rails_helper'
require "#{Rails.root}/lib/process_health_middleware"

describe WikiWhoHealthCheckWorker do
  let(:worker) { described_class.new }
  let(:request_stub) do
    url = 'https://wikiwho-rs.wmcloud.org/en/whocolor/v1.0.0-beta/Nancy%20Tuana/743260088/'
    stub_request(:get, url).with(query: { origin: '*', since: '2016-01-01T00:00:00.000Z' })
  end
  let(:authorship) do
    {
      success: true, rev_id: 743_260_088,
      extended_html: '<span class="editor-token token-editor-319203" id="token-3">Nancy</span>',
      tokens: [[0, 'nancy', 743_260_088, [], [], '319203', 0]]
    }
  end

  def run_check
    ProcessHealthMiddleware.new.call(worker, {}, 'default') { worker.perform }
  end

  def health(now = Time.current)
    AssessProcessHealth.new(now:).rows.find { |row| row.entry.key == described_class.name }
  end

  it 'reports a failure, clears it on recovery and goes stale if checks stop' do
    allow(Features).to receive(:wiki_ed?).and_return(false)
    request_stub.to_return({ status: 503 }, { body: authorship.to_json })
    expect { run_check }.to raise_error('WhoColor returned HTTP 503')
    expect(health.status).to eq(:failing)
    expect(health.record.last_error).to include('HTTP 503')

    run_check
    expect(health.status).to eq(:ok)
    expect(health(59.minutes.from_now).status).to eq(:ok)
    expect(health(61.minutes.from_now).status).to eq(:stale)
  end

  it 'lets the health middleware handle network timeouts' do
    allow(Features).to receive(:wiki_ed?).and_return(true)
    request_stub.to_timeout
    expect { run_check }.to raise_error(Faraday::ConnectionFailed)
    expect(health.status).to eq(:failing)
  end

  it 'reports malformed JSON without including the response body' do
    request_stub.to_return(body: '<html>Proxy error</html>')
    expect { worker.perform }.to raise_error('WhoColor returned invalid JSON')
  end

  it 'rejects a processing response even with HTTP 200' do
    request_stub.to_return(body: { success: false }.to_json)
    expect { worker.perform }.to raise_error('WhoColor did not report success')
  end

  it 'rejects highlights for another revision' do
    request_stub.to_return(body: authorship.merge(rev_id: 123).to_json)
    expect { worker.perform }.to raise_error('WhoColor returned the wrong revision')
  end

  it 'requires visible text highlighted for the expected editor' do
    html = '<span class="editor-token token-editor-319203"></span>Nancy'
    request_stub.to_return(body: authorship.merge(extended_html: html).to_json)
    expect { worker.perform }.to raise_error('Missing WhoColor highlights')
  end

  it 'requires the editor ID in the token data used by the legend' do
    tokens = [[0, 'nancy', 743_260_088, [], [], '123', 0]]
    request_stub.to_return(body: authorship.merge(tokens:).to_json)
    expect { worker.perform }.to raise_error('Missing WhoColor author tokens')
  end
end
