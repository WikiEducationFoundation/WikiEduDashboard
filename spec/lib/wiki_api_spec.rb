# frozen_string_literal: true

require 'rails_helper'
require "#{Rails.root}/lib/wiki_api"

class UnexpectedError < StandardError; end

describe WikiApi do
  describe '#query' do
    it 'omits search excerpts from Sentry while retaining query diagnostics' do
      allow(Sentry).to receive(:capture_exception)
      allow_any_instance_of(MediawikiApi::Client).to receive(:query)
        .with(hash_including(srsearch: 'words from a flagged window'))
        .and_raise(Faraday::TimeoutError)

      described_class.new.query(list: 'search', srsearch: 'words from a flagged window')
      expect(Sentry).to have_received(:capture_exception).with(
        anything,
        hash_including(extra: hash_including(query: [{ list: 'search', http_method: :get }]))
      )
    end
  end

  describe '#action' do
    it 'routes an arbitrary action through the API client and returns the response' do
      response = double('response')
      expect_any_instance_of(MediawikiApi::Client).to receive(:send)
        .with(:action, 'parse', { text: 'x' }).and_return(response)
      expect(described_class.new.action('parse', text: 'x')).to eq(response)
    end

    it 'retries 429 rate-limits with backoff, then returns nil' do
      allow_any_instance_of(MediawikiApi::Client).to receive(:send)
        .and_raise(MediawikiApi::HttpError.new(429))
      allow_any_instance_of(described_class).to receive(:sleep)
      expect_any_instance_of(described_class).to receive(:log_error).once
      expect(described_class.new.action('parse', text: 'x')).to be_nil
    end

    it 'lets the caller bubble API errors without retry' do
      allow_any_instance_of(MediawikiApi::Client).to receive(:send)
        .and_raise(MediawikiApi::ApiError)
      expect do
        described_class.new.action('compare', {}) { |e| e.is_a?(MediawikiApi::ApiError) }
      end.to raise_error(MediawikiApi::ApiError)
    end
  end

  describe 'handles errors by calling ApiErrorHandling method and raising a PageFetchError' do
    let(:subject) { described_class.new.get_page_content('Ragesoss') }

    it 'handles mediawiki 503 errors gracefully' do
      stub_wikipedia_503_error
      expect { subject }.to raise_error(
        WikiApi::PageFetchError,
        /Failed to fetch content for Ragesoss with response status: 503/
      )
    end

    it 'handles timeout errors gracefully' do
      allow_any_instance_of(MediawikiApi::Client).to receive(:send)
        .and_raise(Faraday::TimeoutError)
      expect_any_instance_of(described_class).to receive(:log_error).once
      expect { subject }.to raise_error(
        WikiApi::PageFetchError,
        /Failed to fetch content for Ragesoss with response status: nil/
      )
    end

    it 'handles API errors gracefully' do
      allow_any_instance_of(MediawikiApi::Client).to receive(:send)
        .and_raise(MediawikiApi::ApiError)
      expect_any_instance_of(described_class).to receive(:log_error).once
      expect { subject }.to raise_error(
        WikiApi::PageFetchError,
        /Failed to fetch content for Ragesoss with response status: nil/
      )
    end

    it 'handles HTTP errors gracefully' do
      allow_any_instance_of(MediawikiApi::Client).to receive(:send)
        .and_raise(MediawikiApi::HttpError, '')
      expect_any_instance_of(described_class).to receive(:log_error).once
      expect { subject }.to raise_error(
        WikiApi::PageFetchError,
        /Failed to fetch content for Ragesoss with response status: nil/
      )
    end

    it 'bubbles errors the caller wants to handle, without retry or Sentry capture' do
      api_error = MediawikiApi::ApiError.new
      call_count = 0
      allow_any_instance_of(MediawikiApi::Client).to receive(:send) do
        call_count += 1
        raise api_error
      end
      expect_any_instance_of(described_class).not_to receive(:log_error)
      expect do
        described_class.new.query(titles: 'X') { |e| e.is_a?(MediawikiApi::ApiError) }
      end.to raise_error(MediawikiApi::ApiError)
      expect(call_count).to eq(1)
    end

    it 'still retries and logs errors the caller declines to handle' do
      api_error = MediawikiApi::ApiError.new
      call_count = 0
      allow_any_instance_of(MediawikiApi::Client).to receive(:send) do
        call_count += 1
        raise api_error
      end
      expect_any_instance_of(described_class).to receive(:log_error).once
      result = described_class.new.query(titles: 'X') { |_e| false }
      expect(result).to be_nil
      expect(call_count).to eq(3)
    end

    it 'ticks update_service.record_too_many_requests for each 429 observed' do
      update_service = double('UpdateService', record_too_many_requests: nil)
      allow_any_instance_of(MediawikiApi::Client).to receive(:send)
        .and_raise(MediawikiApi::HttpError.new(429))
      allow_any_instance_of(described_class).to receive(:sleep)
      expect_any_instance_of(described_class).to receive(:log_error).once
      # 3 tries → 3 observed 429s
      expect(update_service).to receive(:record_too_many_requests).exactly(3).times
      described_class.new(nil, update_service).query(titles: 'X')
    end

    it 'tags Sentry with http_status and host when the final error is a 429' do
      allow(Sentry).to receive(:capture_exception)
      allow_any_instance_of(MediawikiApi::Client).to receive(:send)
        .and_raise(MediawikiApi::HttpError.new(429))
      allow_any_instance_of(described_class).to receive(:sleep)
      described_class.new.query(titles: 'X')
      expect(Sentry).to have_received(:capture_exception).with(
        anything,
        hash_including(tags: hash_including(http_status: 429, host: 'en.wikipedia.org'))
      )
    end

    it 'does not add http_status tag when the final error is not a 429' do
      allow(Sentry).to receive(:capture_exception)
      allow_any_instance_of(MediawikiApi::Client).to receive(:send)
        .and_raise(MediawikiApi::ApiError)
      described_class.new.query(titles: 'X')
      expect(Sentry).to have_received(:capture_exception).with(
        anything,
        hash_excluding(tags: hash_including(:http_status))
      )
    end

    context 'Retry-After handling on 429' do
      def http_error_with_retry_after(value)
        response = instance_double('Faraday::Response',
                                   status: 429, headers: { 'Retry-After' => value })
        MediawikiApi::HttpError.new(response)
      end

      it 'sleeps the integer seconds the server requested' do
        allow_any_instance_of(MediawikiApi::Client).to receive(:send)
          .and_raise(http_error_with_retry_after('12'))
        expect_any_instance_of(described_class).to receive(:sleep).with(12).at_least(:once)
        described_class.new.query(titles: 'X')
      end

      it 'falls back to a 5-second default when Retry-After is absent' do
        response = instance_double('Faraday::Response', status: 429, headers: {})
        allow_any_instance_of(MediawikiApi::Client).to receive(:send)
          .and_raise(MediawikiApi::HttpError.new(response))
        expect_any_instance_of(described_class).to receive(:sleep).with(5).at_least(:once)
        described_class.new.query(titles: 'X')
      end

      it 'falls back to 5 s when the header is unparseable' do
        allow_any_instance_of(MediawikiApi::Client).to receive(:send)
          .and_raise(http_error_with_retry_after('Wed, 21 Oct 2026 07:28:00 GMT'))
        expect_any_instance_of(described_class).to receive(:sleep).with(5).at_least(:once)
        described_class.new.query(titles: 'X')
      end

      it 'caps absurdly long Retry-After values at 60 s' do
        allow_any_instance_of(MediawikiApi::Client).to receive(:send)
          .and_raise(http_error_with_retry_after('3600'))
        expect_any_instance_of(described_class).to receive(:sleep).with(60).at_least(:once)
        described_class.new.query(titles: 'X')
      end

      it 'puts the requested Retry-After value in Sentry extra' do
        allow(Sentry).to receive(:capture_exception)
        allow_any_instance_of(MediawikiApi::Client).to receive(:send)
          .and_raise(http_error_with_retry_after('30'))
        allow_any_instance_of(described_class).to receive(:sleep)
        described_class.new.query(titles: 'X')
        expect(Sentry).to have_received(:capture_exception).with(
          anything,
          hash_including(extra: hash_including(retry_after: 30))
        )
      end

      it 'omits retry_after from Sentry extra when no header was sent' do
        allow(Sentry).to receive(:capture_exception)
        response = instance_double('Faraday::Response', status: 429, headers: {})
        allow_any_instance_of(MediawikiApi::Client).to receive(:send)
          .and_raise(MediawikiApi::HttpError.new(response))
        allow_any_instance_of(described_class).to receive(:sleep)
        described_class.new.query(titles: 'X')
        expect(Sentry).to have_received(:capture_exception).with(
          anything,
          hash_excluding(extra: hash_including(:retry_after))
        )
      end
    end
  end

  describe '#get_page_content' do
    it 'returns the content of a page' do
      VCR.use_cassette 'wiki/course_list' do
        title = 'Wikipedia:Education program/Dashboard/test_ids'
        response = described_class.new.get_page_content(title)
        expect(response).to eq("439\n456\n351")
      end
    end

    it 'returns a UTF-8 string' do
      VCR.use_cassette 'wiki/utf8' do
        title = 'Montreal'
        response = described_class.new.get_page_content(title)
        expect(response.encoding.name).to eq('UTF-8')
        expect(response).to include('Montréal')
      end
    end

    # This is really a test that User#talk_page is returning the format
    # expected by the API, and not a URL-encoded page title.
    it 'gets the content of a user talk page with special characters' do
      user = build(:user, username: 'Julie209!')
      VCR.use_cassette 'wiki/user_talk' do
        response = described_class.new.get_page_content(user.talk_page)
        expect(response).not_to be_blank
      end
    end
  end

  describe '#page_edited_by' do
    let(:wiki) { Wiki.find_by(language: 'en', project: 'wikipedia') }
    let(:subject) { described_class.new(wiki) }

    it 'returns the title and namespace of an article the user has edited' do
      VCR.use_cassette 'wiki/page_edited_by' do
        expect(subject.page_edited_by('Ragesoss', 'American Civil War'))
          .to eq(title: 'American Civil War', namespace: 0)
      end
    end

    it 'follows a redirect to the article the user edited' do
      VCR.use_cassette 'wiki/page_edited_by' do
        expect(subject.page_edited_by('Ragesoss', 'US Civil War'))
          .to eq(title: 'American Civil War', namespace: 0)
      end
    end

    it 'returns nil when the user has not edited the article' do
      VCR.use_cassette 'wiki/page_edited_by' do
        expect(subject.page_edited_by('Ragesoss', 'Ada Lovelace')).to be_nil
      end
    end

    it 'returns a page the user has edited outside mainspace, with its namespace' do
      VCR.use_cassette 'wiki/page_edited_by' do
        expect(subject.page_edited_by('Ragesoss', 'User:Ragesoss'))
          .to eq(title: 'User:Ragesoss', namespace: 2)
      end
    end

    it 'returns nil when the user has only edited the article before the given time' do
      VCR.use_cassette 'wiki/page_edited_by' do
        expect(subject.page_edited_by('Ragesoss', 'American Civil War',
                                      since: Time.zone.parse('2026-01-01')))
          .to be_nil
      end
    end
  end

  describe '#page_title' do
    let(:wiki) { Wiki.find_by(language: 'en', project: 'wikipedia') }
    let(:subject) { described_class.new(wiki) }

    it 'returns the title of the page a revision belongs to' do
      VCR.use_cassette 'wiki/page_title' do
        expect(subject.page_title(revision_id: 1315039613)).to eq('List of hystricids')
      end
    end

    it 'returns the title of the page with a page id' do
      VCR.use_cassette 'wiki/page_title' do
        expect(subject.page_title(page_id: 20408)).to eq('Marie Curie')
      end
    end

    it 'returns nil for a revision that does not exist' do
      VCR.use_cassette 'wiki/page_title' do
        expect(subject.page_title(revision_id: 99999999999)).to be_nil
      end
    end

    it 'returns nil for a page id that does not exist' do
      VCR.use_cassette 'wiki/page_title' do
        expect(subject.page_title(page_id: 99999999999)).to be_nil
      end
    end
  end

  describe '#fetch_all' do
    it 'returns the same data as a single complete query would' do
      VCR.use_cassette 'wiki/continue_response' do
        titles = %(apple Fruit ecosystem Pear)
        # With a low palimit, this query will need to continue
        continue_query = { titles:,
                           prop: 'pageassessments',
                           redirects: 'true',
                           palimit: 2 }
        # With a high palimit, this query will not need to continue
        complete_query = continue_query.merge(palimit: 50)
        complete = described_class.new.send(:fetch_all, complete_query)
        continue = described_class.new.send(:fetch_all, continue_query)
        expect(complete).to eq(continue)
      end
    end
  end

  describe '#get_article_ratings' do
    it 'returns the ratings of articles' do
      VCR.use_cassette 'wiki/article_ratings' do
        # A single article
        response = described_class.new.get_article_rating('History_of_biology')
        expect(response['History_of_biology']).to eq('fa')

        # A single non-existant article
        response = described_class.new.get_article_rating('THIS_IS_NOT_A_REAL_ARTICLE_TITLE')
        expect(response['THIS_IS_NOT_A_REAL_ARTICLE_TITLE']).to eq(nil)

        # A mix of existing and non-existant, including ones with niche ratings.
        # Some of these ratings may change over time.
        articles = [
          'History_of_biology', # fa
          'A_Clash_of_Kings', # c
          'Ecology', # ga
          'Fast_inverse_square_root', # ga
          'Latericaecum', # unassessed
          'List_of_Oregon_ballot_measures', # list
          'The_American_Monomyth', # stub
          'Drug_Trafficking_Safe_Harbor_Elimination_Act', # start
          'Energy_policy_of_the_United_States', # b
          'List_of_camouflage_methods', # fl
          'THIS_IS_NOT_A_REAL_ARTICLE_TITLE', # does not exist
          '1804_Snow_hurricane', # a
          'Barton_S._Alexander', # a
          'Bell_number', # b, formerly bplus
          'List_of_Canadian_plants_by_family_S', # sl
          'Antarctica_(disambiguation)', # disambig
          '2015_Pacific_typhoon_season', # start
          'Sex_trafficking', # c
          'American_Civil_War_prison_camps' # cl, but reported as c
        ]

        response = described_class.new.get_article_rating(articles)
        expect(response['History_of_biology']).to eq('fa')
        expect(response['THIS_IS_NOT_A_REAL_ARTICLE_TITLE']).to eq(nil)
        expect(response['Bell_number']).to eq('b')
      end
    end
  end

  describe '#get_user_id' do
    context 'for an English Wikipedia users' do
      let(:wiki) { Wiki.new(language: 'en', project: 'wikipedia') }

      it 'returns the correct user_id for all types of usernames' do
        usernames = { 'Ragesoss' => 319203,
                      'LiAnna (Wiki Ed)' => 21102089, # spaces and parens
                      'ערן' => 7201119, # Hebrew characters
                      'JRicker,PhD' => 17137867, # comma
                      'Evol&Glass' => 22403865, # ampersand
                      "Jack's nomadic mind" => 26211578, # apostrophe
                      '!!Aaapplesauce' => 11274650 } # exclamation

        VCR.use_cassette 'wiki/get_user_id_en_wiki' do
          usernames.each do |username, id|
            result = described_class.new(wiki).get_user_id(username)
            expect(result).to eq(id)
          end
        end
      end
    end

    context 'for a Spanish Wikipedia user' do
      let(:wiki) { Wiki.new(language: 'es', project: 'wikipedia') }
      let(:username) { 'Ragesoss' }

      it 'returns the correct user_id' do
        VCR.use_cassette 'wiki/get_user_id_es_wiki' do
          result = described_class.new(wiki).get_user_id(username)
          expect(result).to eq(772153)
        end
      end
    end

    it 'returns nil for usernames that do not exist' do
      VCR.use_cassette 'wiki/get_user_id_nonexistent' do
        username = 'RagesossRagesossRagesoss'
        user_id = described_class.new.get_user_id(username)
        expect(user_id).to be_nil
      end
    end
  end

  describe '#get_user_info' do
    let(:wiki) { Wiki.new(language: 'en', project: 'wikipedia') }

    context 'when mediawiki query returns nil' do
      it 'returns early without raising an error' do
        allow_any_instance_of(described_class).to receive(:mediawiki).and_return(nil)
        expect { described_class.new.get_user_info('Ragesoss') }.not_to raise_error
        expect(described_class.new.get_user_info('Ragesoss')).to be_nil
      end
    end
  end

  describe '#redirect?' do
    let(:wiki) { Wiki.new(language: 'en', project: 'wikipedia') }
    let(:subject) { described_class.new(wiki).redirect?(title) }

    context 'when title is a redirect' do
      let(:title) { 'Athletics_in_Epic_Poetry' }

      it 'returns true' do
        VCR.use_cassette 'wiki/redirect' do
          expect(subject).to eq(true)
        end
      end
    end

    context 'when title is not a redirect' do
      let(:title) { 'Selfie' }

      it 'returns false' do
        VCR.use_cassette 'wiki/redirect' do
          expect(subject).to eq(false)
        end
      end
    end

    context 'when title does not exist' do
      let(:title) { 'THIS_PAGE_DOES_NOT_EXIST' }

      it 'returns false' do
        VCR.use_cassette 'wiki/redirect' do
          expect(subject).to eq(false)
        end
      end
    end

    context 'when no data is returned' do
      let(:title) { 'Athletics_in_Epic_Poetry' }

      it 'returns false' do
        stub_request(:any, /.*/).to_return(status: 200, body: '{}', headers: {})
        expect(subject).to eq(false)
      end
    end
  end

  describe '#query with a MediawikiApi::ApiError (no interception block)' do
    before { stub_wiki_validation }

    # MediawikiApi::Client#send_request raises ApiError for HTTP 200 responses
    # that carry a mediawiki-api-error header (e.g. baduser, badtitle).
    # ApiError#response is a MediawikiApi::Response, which does NOT delegate
    # :headers — so retry_after_seconds must not call .headers on it.
    def baduser_error
      body = { 'error' => { 'code' => 'baduser',
                             'info' => 'Invalid value for user parameter.' } }
      faraday = Faraday::Response.new(
        status: 200, body: body.to_json,
        response_headers: { 'mediawiki-api-error' => 'baduser' }
      )
      MediawikiApi::ApiError.new(MediawikiApi::Response.new(faraday, ['error']))
    end

    it 'returns nil instead of raising NoMethodError' do
      allow_any_instance_of(MediawikiApi::Client)
        .to receive(:query) { raise baduser_error }
      wiki = Wiki.get_or_create(language: 'en', project: 'wikipedia')
      expect(described_class.new(wiki).query(list: 'usercontribs',
                                             ucuser: %w[A B])).to be_nil
    end
  end

  describe '#retry_after_seconds' do
    before { stub_wiki_validation }

    it 'parses Retry-After from a real HttpError' do
      faraday = Faraday::Response.new(
        status: 429, body: '{}',
        response_headers: { 'Retry-After' => '7' }
      )
      wiki = Wiki.get_or_create(language: 'en', project: 'wikipedia')
      api = described_class.new(wiki)
      expect(api.send(:retry_after_seconds,
                      MediawikiApi::HttpError.new(faraday))).to eq(7)
    end
  end
end
