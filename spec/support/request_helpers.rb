# frozen_string_literal: true
require 'json' # Ensure JSON is required for to_json

#= Stubs for various requests
module RequestHelpers
  ##################
  # OAuth requests #
  ##################
  # WikiEdits fetches the user's rights with each token; `rights` sets them.
  def stub_token_request(rights: [])
    fake_tokens = { query: { tokens: { csrftoken: 'faketoken+\\' },
                             userinfo: { rights: } } }.to_json
    lang = ENV['wiki_language']
    stub_request(:get, "https://#{lang}.wikipedia.org/w/api.php")
      .with(query: token_query_params('csrf'))
      .to_return(status: 200, body: fake_tokens, headers: {})
  end

  def stub_account_creation_token_request(wiki: nil)
    fake_tokens = { query: { tokens: { createaccounttoken: 'faketoken+\\' },
                             userinfo: { rights: [] } } }.to_json
    lang = wiki&.language || ENV['wiki_language']
    stub_request(:get, "https://#{lang}.wikipedia.org/w/api.php")
      .with(query: token_query_params('createaccount'))
      .to_return(status: 200, body: fake_tokens, headers: {})
  end

  def token_query_params(type)
    { action: 'query', meta: 'tokens|userinfo', uiprop: 'rights', format: 'json', type: }
  end

  def stub_token_request_failure
    token_error = '{"servedby":"mw1135",
      "error": {"code":"mwoauth-invalid-authorization","info":"bar"}}'
    stub_request(:get, /.*wikipedia.*/)
      .to_return(status: 200, body: token_error, headers: {})
  end

  def stub_wikimedia_error(code: 503)
    wikimedia_error = '<!DOCTYPE html><html lang=en><meta charset=utf-8>' \
                      '<title>Wikimedia Error</title></html>'
    stub_request(:get, /.*wikipedia.*/)
      .to_return(status: code, body: wikimedia_error, headers: {})
  end

  def stub_oauth_edit_with_empty_response
    stub_token_request
    stub_request(:post, /.*wikipedia.*/)
      .to_return(status: 200, body: '{}', headers: {})
  end

  def stub_oauth_edit
    # Stub out the posting of content to Wikipedia
    # First the request for edit tokens for a user
    stub_token_request
    # Then the edit request itself
    success = '{"edit":{"result":"Success","pageid":11543696,
              "title":"User:Ragesock","contentmodel":"wikitext",
              "oldrevid":671572777,"newrevid":674946741,
              "newtimestamp":"2015-08-07T05:27:43Z"}}'
    stub_request(:post, /.*wikipedia.*/)
      .to_return(status: 200, body: success, headers: {})
  end

  def stub_account_creation(wiki: nil)
    # Stub out the creation of accounts at Wikipedia
    # First the request for edit tokens for a user
    stub_account_creation_token_request(wiki:)

    # Then the account creation request itself
    success = '{"createaccount":{"status":"PASS", "username":"Ragesock"}}'
    lang = wiki&.language || ENV['wiki_language']
    stub_request(:post, /.*#{lang}.wikipedia.*/)
      .to_return(status: 200, body: success, headers: {})

    # After account creation, stub the query for user info for UserImporter
    stub_list_users_query
  end

  def stub_account_creation_failure_userexists(wiki: nil)
    # Stub out the creation of accounts at Wikipedia
    # First the request for edit tokens for a user
    stub_account_creation_token_request(wiki:)

    # Then the account creation request itself
    failure = '{"createaccount":{"status":"FAIL",
                                 "username":"Ragetest 99", "messagecode": "userexists"}}'
    stub_request(:post, /.*wikipedia.*/)
      .to_return(status: 200, body: failure, headers: {})

    # After account creation, stub the query for user info for UserImporter
    stub_list_users_query
  end

  def stub_account_creation_failure_unexpected(wiki: nil)
    # Stub out the creation of accounts at Wikipedia
    # First the request for edit tokens for a user
    stub_account_creation_token_request(wiki:)

    # Then the account creation request itself
    failure = '{"createaccount":{"username":"Ragetest 99"}}'
    stub_request(:post, /.*wikipedia.*/)
      .to_return(status: 200, body: failure, headers: {})

    # After account creation, stub the query for user info for UserImporter
    stub_list_users_query
  end

  def stub_account_creation_failure_rejected(wiki: nil)
    # Stub out the creation of accounts at Wikipedia
    # First the request for edit tokens for a user
    stub_account_creation_token_request(wiki:)

    # Then the account creation request itself
    failure = '{"createaccount":{"status":"FAIL",
                                 "messagecode":"invalidemailaddress",
                                 "message":"The email address cannot be accepted."}}'
    stub_request(:post, /.*wikipedia.*/)
      .to_return(status: 200, body: failure, headers: {})

    # After account creation, stub the query for user info for UserImporter
    stub_list_users_query
  end

  def stub_account_creation_failure_throttle(wiki: nil)
    # Stub out the creation of accounts at Wikipedia
    # First the request for edit tokens for a user
    stub_account_creation_token_request(wiki:)

    # Then the account creation request itself
    failure = '{"createaccount":{"status":"FAIL",
                                 "messagecode":"acct_creation_throttle_hit"}}'
    stub_request(:post, /.*wikipedia.*/)
      .to_return(status: 200, body: failure, headers: {})

    # After account creation, stub the query for user info for UserImporter
    stub_list_users_query
  end

  def stub_account_creation_failure_captcha(wiki: nil)
    # Stub out the creation of accounts at Wikipedia
    # First the request for edit tokens for a user
    stub_account_creation_token_request(wiki:)

    # Then the account creation request itself
    failure = '{"createaccount":{"status":"FAIL",
                                 "messagecode":"captcha-createaccount-fail"}}'
    stub_request(:post, /.*wikipedia.*/)
      .to_return(status: 200, body: failure, headers: {})

    # After account creation, stub the query for user info for UserImporter
    stub_list_users_query
  end

  def stub_oauth_edit_failure
    stub_token_request
    # Then the edit request itself
    failure = '{"servedby":"mw1135", "error":{"code":"protectedpage",
      "info":"The \"templateeditor\" right is required to edit this page",
      "*":"See https://en.wikipedia.org/w/api.php for API usage"}}'
    stub_request(:post, /.*wikipedia.*/)
      .to_return(status: 200, body: failure, headers: {})
  end

  def stub_edit_failure_blocked
    stub_token_request
    failure = '{"servedby":"mw1135", "error":{"code":"blocked",
      "info":"You have been blocked from editing.",
      "*":"See http://en.wikipedia.org/w/api.php for API usage"}}'
    stub_request(:post, /.*wikipedia*/)
      .to_return(status: 200, body: failure, headers: {})
  end

  def stub_edit_failure_autoblocked
    stub_token_request
    failure = '{"servedby":"mw1135", "error":{"code":"autoblocked",
      "info":"Your IP address has been blocked automatically.",
      "*":"See http://en.wikipedia.org/w/api.php for API usage"}}'
    stub_request(:post, /.*wikipedia*/)
      .to_return(status: 200, body: failure, headers: {})
  end

  def stub_oauth_edit_abusefilter
    stub_token_request
    # Then the edit request itself
    failure = '{"edit":{"result":"Failure","code":"abusefilter-warning-email",
              "info":"Hit AbuseFilter: Adding emails in articles",
              "warning":"LOTS OF WARNING TEXT"}}'
    stub_request(:post, /.*wikipedia.*/)
      .to_return(status: 200, body: failure, headers: {})
  end

  # If there's only one instance of a blocked link, MediaWiki returns an array for matches.
  def stub_oauth_edit_spamblock
    stub_token_request
    failure = '{"error":{"code":"spamblacklist",
              "spamblacklist":{"matches":["youtu.be"]}}}'
    stub_request(:post, /.*wikipedia.*/)
      .to_return(status: 200, body: failure, headers: {})
  end

  # If there are multiple links hitting the filter, MediaWiki may return an object of matches.
  def stub_oauth_edit_spamblock_multiple
    stub_token_request
    failure = '{"error":{"code":"spamblacklist",
              "spamblacklist":{"matches":{"0":"ur1.ca","4":"bit.ly/foo"}}}}'
    stub_request(:post, /.*wikipedia.*/)
      .to_return(status: 200, body: failure, headers: {})
  end

  def stub_oauth_edit_captcha
    stub_token_request
    failure = '{"edit":{"result":"Failure","captcha":{"id":1234567,
      "mime":"image/png","type":"image",
      "url":"/w/index.php?title=Special:Captcha/image&wpCaptchaId=1234567"}}}'
    stub_request(:post, /.*wikipedia.*/)
      .to_return(status: 200, body: failure, headers: {})
  end

  def stub_oauth_options_success
    stub_token_request
    success = '{"options":"success"}'
    stub_request(:post, /.*wikipedia.*/)
      .to_return(status: 200, body: success, headers: {})
  end

  def stub_oauth_options_warning
    stub_token_request
    success = '{"warnings":{"options":{"*":"Validation error for \'visualeditor-enable\': not a v' \
              'alid preference"}}, "options":"success"}'
    stub_request(:post, /.*wikipedia.*/)
      .to_return(status: 200, body: success, headers: {})
  end

  ############################
  # MediaWiki query requests #
  ############################
  def stub_contributors_query
    response = +'{"continue":{"pccontinue":"2169951|5094","continue":"||"},
                 "query":{"normalized":[{"from":"User_talk:Ragesoss","to":"User talk:Ragesoss"}],
                 "pages":{"2169951":{"pageid":2169951,"ns":3,"title":"User talk:Ragesoss",
                 "anoncontributors":17,"contributors":[{"userid":584,"name":"Danny"}]}}}}'

    stub_request(:get, /.*wikipedia.*/)
      .to_return(status: 200, body: response, headers: {})
  end

  def stub_raw_action
    stub_request(:get, %r{.*wikipedia.org/w/index.php\?action=raw.*})
      .to_return(status: 200, body: +'[[wikitext]]', headers: {})
  end

  # Answers the action API query CurrentPageContent makes, for any page.
  # Empty content stands for a page that does not exist.
  def stub_current_page_content(content = '[[wikitext]]')
    page = content.empty? ? { missing: true } : { revisions: [{ slots: { main: { content: } } }] }
    stub_request(:get, %r{wikipedia\.org/w/api\.php\?.*prop=revisions})
      .to_return(status: 200, headers: { 'Content-Type' => 'application/json' },
                 body: { batchcomplete: true, query: { pages: [page] } }.to_json)
  end

  # Stub the clients before they make network lookups to load the article rating.
  def stub_revision_feedback(title)
    rev_id = 123
    content = instance_double(WikiApi::ArticleContent)
    allow(WikiApi::ArticleContent).to receive(:new).and_return(content)
    allow(content).to receive(:latest_revision_id).with(title).and_return(rev_id)

    data = { rev_id.to_s => { 'features' => {}, 'prediction' => 'C' } }
    lift_wing = instance_double(LiftWingApi)
    allow(LiftWingApi).to receive(:new).and_return(lift_wing)
    allow(lift_wing).to receive(:get_revision_data).with([rev_id]).and_return(data)
  end

  def stub_info_query
    stub_request(:get, /.*&prop=info.*/)
      .to_return(status: 200, body: '{}', headers: {})
  end

  def stub_list_users_query
    stub_request(:get, /.*list=users.*/)
      .to_return(status: 200, body: '{"users":[{"emailable":""}]}', headers: {})
  end

  def stub_list_users_query_with_no_email
    stub_request(:get, /.*list=users.*/)
      .to_return(status: 200, body: '{"users":[{}]}', headers: {})
  end

  def stub_mainspace_query
    stub_request(:get, /.*action=query&titles=.*&format=json&origin=\*/)
      .to_return(status: 200, headers: {}) do |request|
        uri = URI.decode_www_form_component(request.uri.to_s)
        match = uri.match(/titles=([^&]*)/)
        title = match ? match[1] : 'MockTitle'
        ns = title.downcase.start_with?('category:') ? 14 : 0
        {
          body: "{\"query\":{\"pages\":{\"1\":{\"pageid\":1,\"ns\":#{ns},\"title\":\"#{title}\"}}}}"
        }
      end
  end

  def stub_wikipedia_503_error
    stub_request(:get, /.*wikipedia.*/)
      .to_return(status: 503, body: '{}', headers: {})
  end

  # Answers the action API query CheckExperimentUserscript makes for a
  # student's English Wikipedia common.js. Empty content stands for a page that
  # does not exist.
  def stub_common_js(content)
    page = if content.empty?
             { missing: true }
           else
             { revisions: [{ slots: { main: { contentmodel: 'javascript', content: } } }] }
           end
    stub_request(:get, %r{en\.wikipedia\.org/w/api\.php\?.*titles=User:[^&]*/common\.js})
      .to_return(status: 200, headers: { 'Content-Type' => 'application/json' },
                 body: { batchcomplete: true, query: { pages: [page] } }.to_json)
  end

  def stub_commons_503_error
    stub_request(:get, /.*commons.wikimedia.org.*/)
      .to_return(status: 503, body: '', headers: {})
  end

  def stub_wiki_validation
    wikis = [
      'incubator.wikimedia.org',
      'es.wikipedia.org',
      'pt.wikipedia.org',
      'zh.wikipedia.org',
      'mr.wikipedia.org',
      'eu.wikipedia.org',
      'fa.wikipedia.org',
      'fr.wikipedia.org',
      'ru.wikipedia.org',
      'simple.wikipedia.org',
      'tr.wikipedia.org',
      'en.wiktionary.org',
      'es.wiktionary.org',
      'fr.wiktionary.org',
      'ta.wiktionary.org',
      'es.wikibooks.org',
      'en.wikibooks.org',
      'ar.wikibooks.org',
      'en.wikivoyage.org',
      'wikisource.org',
      'es.wikisource.org',
      'pa.wikisource.org',
      'www.wikidata.org',
      'en.wikinews.org',
      'pl.wikiquote.org',
      'de.wikiversity.org',
      'commons.wikimedia.org',
      'de.wikipedia.org',
      'en.wikipedia.org',
      'fr.wikipedia.org',
      'gl.wikipedia.org',
      'nl.wikipedia.org',
      'sv.wikipedia.org',
      'uk.wikipedia.org',
      'kn.wikipedia.org',
      'cbk-zam.wikipedia.org',
      'en.wikisource.org'
    ]

    wikis.each do |wiki|
      stub_request(:get, "https://#{wiki}/w/api.php?action=query&format=json&meta=siteinfo")
        .to_return(status: 200,
                   body: "{\"query\":{\"general\":{\"servername\":\"#{wiki}\"}}}",
                   headers: {})
    end
  end

  def stub_block_log_query
    response =
      '{"batchcomplete":"",
        "continue":{"lecontinue":"20180821221509|92647450","continue":"-||"},
        "query":{"logevents":[
          {"logid":92647503,
          "ns":2,
          "title":"User:Verdantpowerinc",
          "pageid":0,
          "logpage":0,
          "params":{"duration":"infinite","flags":["noautoblock"]},
          "type":"block",
          "action":"block",
          "user":"Drmies",
          "timestamp":"2018-08-21T22:19:01Z",
          "comment":"{{uw-softerblock}} <!-- Promotional username, soft block -->"}]}}'

    stub_request(:get, /.*wikipedia.*/)
      .to_return(status: 200, body: response, headers: {})
  end

  def stub_course_response_body
    response =
      '{
      "course": {
        "id": 17794,
        "title": "4A Wikipedia Assignment",
        "description": "Students will edit science articles-primarily physics.
        They will add content, images and references",
        "start": "2024-02-12T00: 00: 00.000Z",
        "end": "2024-06-14T23: 59: 59.000Z",
        "school": "Riverside City College",
        "subject": "Science Communication",
        "slug": "Riverside_City_College/4A_Wikipedia_Assignment_(Spring_2024)",
        "url": "https: //en.wikipedia.org/wiki/Wikipedia:Wiki_Ed/Riverside_City_College
        4A_Wikipedia_Assignment_(Spring_2024)",
        "submitted": true,
        "expected_students": 36,
        "timeline_start": "2024-02-12T00:00:00.000Z",
        "timeline_end": "2024-06-14T23:59:59.000Z",
        "day_exceptions": ",20240219",
        "weekdays": "0101000",
        "no_day_exceptions": false,
        "updated_at": "2024-06-18T21:20:34.000Z",
        "string_prefix": "courses",
        "use_start_and_end_times": false,
        "type": "ClassroomProgramCourse",
        "home_wiki": { "id": 1, "language": "en", "project": "wikipedia" },
        "character_sum": 8225,
        "upload_count": 0,
        "uploads_in_use_count": 0,
        "upload_usages_count": 0,
        "cloned_status": null,
        "flags": {
          "academic_system": null,
          "format": "In-person",
          "timeline_enabled": true,
          "wiki_edits_enabled": true,
          "online_volunteers_enabled": false,
          "disable_student_emails": false,
          "stay_in_sandbox": false,
          "retain_available_articles": true,
          "edit_settings": {
            "wiki_course_page_enabled": true,
            "assignment_edits_enabled": true,
            "enrollment_edits_enabled": true
          },
          "peer_review_count": 1,
          "longest_update": 301,
          "first_update": {
            "enqueued_at": "2023-12-03T15:44:56.633Z",
            "queue_name": "medium_update",
            "queue_latency": 0.007666349411010742
          },
          "update_logs": {
            "14960": {
              "start_time": "2024-06-18T20:35:26.690+00:00",
              "end_time": "2024-06-18T20:35:29.216+00:00",
              "sentry_tag_uuid": "69e140e9-11de-4651-8d19-1d5fcd3b663b",
              "error_count": 0
            }
          },
          "average_update_delay": 300,
          "salesforce_id": "a0fVR000000CwBV",
          "recap_sent_at": "2024-06-15T11:30:04.078Z"
        },
        "level": "Introductory",
        "format": "In-person",
        "private": false,
        "closed?": false,
        "training_library_slug": "students",
        "peer_review_count": 1,
        "needs_update": false,
        "update_until": "2024-07-14T23:59:59.000Z",
        "withdrawn": false,
        "created_at": "2023-12-03T15:22:55.000Z",
        "wikis": [{ "language": "en", "project": "wikipedia" },
                  { "language": "es", "project": "wikipedia" }],
        "namespaces": [],
        "timeline_enabled": true,
        "disable_student_emails": false,
        "academic_system": null,
        "home_wiki_bytes_per_word": 5.175,
        "home_wiki_edits_enabled": true,
        "wiki_edits_enabled": true,
        "assignment_edits_enabled": true,
        "wiki_course_page_enabled": true,
        "enrollment_edits_enabled": true,
        "account_requests_enabled": false,
        "online_volunteers_enabled": false,
        "progress_tracker_enabled": true,
        "stay_in_sandbox": false,
        "no_sandboxes": false,
        "retain_available_articles": true,
        "review_bibliography": false,
        "term": "Spring 2024",
        "legacy": false,
        "ended": true,
        "published": true,
        "closed": false,
        "enroll_url": "https: //dashboard.wikiedu.org/courses/Riverside_City_College
        /4A_Wikipedia_Assignment_(Spring_2024)/enroll/",
        "wiki_string_prefix": "articles",
        "returning_instructor": true,
        "created_count": "0",
        "edited_count": "10",
        "article_count": 10,
        "edit_count": "177",
        "student_count": 36,
        "trained_count": 9,
        "word_count": "1.59K",
        "references_count": "13",
        "view_count": "275K",
        "character_sum_human": "8.23K",
        "updates": {
          "average_delay": 300,
          "last_update": {
            "start_time": "2024-06-18T21:20:31.489+00:00",
            "end_time": "2024-06-18T21:20:34.301+00:00",
            "sentry_tag_uuid": "64ae491f-2e54-4059-880d-b479cc81adac",
            "error_count": 0
          }
        },
        "passcode": "****",
        "canUploadSyllabus": false
      }
    }'

    url = 'https://dashboard.wikiedu.org/courses/Riverside_City_College' \
          '/4A_Wikipedia_Assignment_(Spring_2024)/course.json'
    stub_request(:get, url)
      .to_return(status: 200, body: response, headers: {})
  end

  def stub_categories
    categories_response_body =
      '{
      "course": {
        "categories": [
          {
            "name": "Category 0",
            "depth": 0,
            "source": "Source 0",
            "wiki": {
              "id": 1,
              "language": "en",
              "project": "wikipedia"
            }
          }
        ]
      }
    }'

    url = 'https://dashboard.wikiedu.org/courses/Riverside_City_College' \
          '/4A_Wikipedia_Assignment_(Spring_2024)/categories.json'
    stub_request(:get, url)
      .to_return(status: 200, body: categories_response_body, headers: {})
  end

  def stub_timeline
    timeline_response_body =
      '{
      "course": {
        "weeks": [
          {
            "id": 57366,
            "order": 1,
            "start_date_raw": "2022-01-09T00:00:00.000Z",
            "end_date_raw": "2022-01-15T23:59:59.999Z",
            "start_date": "01/09",
            "end_date": "01/15",
            "title": null,
            "blocks": [
              {
                "id": 127799,
                "kind": 0,
                "content": "Welcome to your Wikipedia assignment course timeline.
                            This page guides you through the steps you will need to
                            complete for your Wikipedia assignment, with links to training
                            modules and your classmates work spaces. Your course has
                            been assigned a Wikipedia Expert. You can reach them
                            through the Get Help button at the top of this page.",
                "week_id": 57366,
                "title": "Introduction to the Wikipedia assignment",
                "order": 1,
                "due_date": null,
                "points": null,
                "training_module_ids": [1, 15]
              }
            ]
          }
        ]
      }
    }'
    url = 'https://dashboard.wikiedu.org/courses/Riverside_City_College' \
          '/4A_Wikipedia_Assignment_(Spring_2024)/timeline.json'
    stub_request(:get, url)
      .to_return(status: 200, body: timeline_response_body, headers: {})
  end

  def stub_users
    users_response_body =
      '{
      "course": {
        "users": [
          {
            "role": 1,
            "id": 28451264,
            "username": "Joshua Stone"
          },
          {
            "role": 4,
            "id": 22694295,
            "username": "Helaine (Wiki Ed)"
          },
          {
            "role": 0,
            "id": 28515697,
            "username": "CharlieJ385"
          },
          {
            "role": 0,
            "id": 28515751,
            "username": "Diqi Yan"
          }
        ]
      }
    }'

    url = 'https://dashboard.wikiedu.org/courses/Riverside_City_College' \
          '/4A_Wikipedia_Assignment_(Spring_2024)/users.json'
    stub_request(:get, url)
      .to_return(status: 200, body: users_response_body, headers: {})
  end

  def stub_training_modules
    url = 'https://dashboard.wikiedu.org/training_modules.json'
    body = {
      training_modules: [
        { id: 1, slug: 'wikipedia-essentials', name: 'Wikipedia essentials', kind: 0 },
        { id: 15, slug: 'editing-basics', name: 'Editing basics', kind: 1 }
      ]
    }.to_json
    stub_request(:get, url)
      .to_return(status: 200, body: body, headers: {})
  end

  def stub_course
    stub_course_response_body
    stub_categories
    stub_training_modules
    stub_timeline
    stub_users
  end

  def stub_reference_counter_batch_response(project:, language:, num_refs:)
    url = "https://reference-counter.toolforge.org/api/v1/references/#{project}/#{language}"
    stub_request(:post, url)
      .to_return(
        status: 200,
        body: lambda do |request|
          rev_ids = JSON.parse(request.body).fetch('rev_ids', [])
          rev_ids.to_h do |rev_id|
            num_ref = num_refs[rev_id.to_s]
            # nil signals a deleted/suppressed revision; real API returns 'error' => 'no content'
            entry = if num_ref.nil?
                      { 'num_ref' => nil, 'error' => 'no content' }
                    else
                      { 'num_ref' => num_ref }
                    end
            [rev_id.to_s, entry]
          end.to_json
        end,
        headers: { 'Content-Type' => 'application/json' }
      )
  end

  def stub_es_wiktionary_reference_counter_response
    stub_reference_counter_batch_response(
      project: 'wiktionary', language: 'es',
      num_refs: { '5006940' => 10, '5006942' => 4, '5006946' => 2, '6115106' => nil }
    )
  end

  def stub_es_wikipedia_reference_counter_reponse
    stub_reference_counter_batch_response(
      project: 'wikipedia', language: 'es',
      num_refs: { '157412237' => 111, '157417768' => 42 }
    )
  end

  def stub_en_wikipedia_reference_counter_reponse
    stub_reference_counter_batch_response(
      project: 'wikipedia', language: 'en',
      num_refs: { '829840090' => 132, '829840091' => 1 }
    )
  end

  def stub_400_wiki_reference_counter_response
    stub_request(:post, 'https://reference-counter.toolforge.org/api/v1/references/wikipedia/en')
      .to_return(
        status: 400,
        body: { 'code' => 400, 'name' => 'Bad Request',
                'description' => "Request body must be JSON with a 'rev_ids' array." }.to_json,
        headers: { 'Content-Type' => 'application/json' }
      )
  end
end
