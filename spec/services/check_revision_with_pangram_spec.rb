# frozen_string_literal: true

require 'rails_helper'

describe CheckRevisionWithPangram do
  let(:en_wiki) { Wiki.default_wiki }
  let(:course) { create(:course) }
  let(:user) { create(:user) }
  # Based on https://en.wikipedia.org/w/index.php?title=User:100110Z/Five-a-side_football&oldid=1327139425
  let(:simplified_pangram_response) do
    { 'stage' => 'STAGE_SUCCESS',
      'text' => 'example',
      'version' => '4.0',
      'headline' => 'AI Generated',
      'prediction' => 'We believe that this entire text is AI.',
      'prediction_short' => 'AI',
      'fraction_ai' => 1.0,
      'fraction_ai_assisted' => 0.0,
      'fraction_human' => 0.0,
      'num_ai_segments' => 3,
      'num_ai_assisted_segments' => 0,
      'num_human_segments' => 0,
      'windows' =>
        [{ 'text' => 'first window',
           'label' => 'AI-Generated',
           'ai_assistance_score' => 1.0,
           'confidence' => 'High',
           'start_index' => 0,
           'end_index' => 2281,
           'word_count' => 359,
           'token_length' => 483,
           'is_humanized' => false,
           'humanizer_score' => 0.00444 },
         { 'text' => 'second window',
           'label' => 'AI-Generated',
           'ai_assistance_score' => 0.9982278487261604,
           'confidence' => 'High',
           'start_index' => 2281,
           'end_index' => 4737,
           'word_count' => 358,
           'token_length' => 476,
           'is_humanized' => false,
           'humanizer_score' => 0.0021 },
         { 'text' => 'third window',
           'label' => 'AI-Generated',
           'ai_assistance_score' => 0.9959831237792969,
           'confidence' => 'High',
           'start_index' => 4737,
           'end_index' => 5202,
           'word_count' => 72,
           'token_length' => 94,
           'is_humanized' => false,
           'humanizer_score' => 0.0 }],
      'dashboard_link' => 'https://www.pangram.com/history/7980768b-0b15-4d42-ad62-30ba8cf0e92f' }
  end
  let(:stored_simplified_pangram_response) do
    { 'stage' => 'STAGE_SUCCESS',
      'version' => '4.0',
      'headline' => 'AI Generated',
      'prediction' => 'We believe that this entire text is AI.',
      'prediction_short' => 'AI',
      'fraction_ai' => 1.0,
      'fraction_ai_assisted' => 0.0,
      'fraction_human' => 0.0,
      'num_ai_segments' => 3,
      'num_ai_assisted_segments' => 0,
      'num_human_segments' => 0,
      'windows' =>
        [{ 'label' => 'AI-Generated',
           'ai_assistance_score' => 1.0,
           'confidence' => 'High',
           'start_index' => 0,
           'end_index' => 2281,
           'word_count' => 359,
           'token_length' => 483,
           'is_humanized' => false,
           'humanizer_score' => 0.00444 },
         { 'label' => 'AI-Generated',
           'ai_assistance_score' => 0.9982278487261604,
           'confidence' => 'High',
           'start_index' => 2281,
           'end_index' => 4737,
           'word_count' => 358,
           'token_length' => 476,
           'is_humanized' => false,
           'humanizer_score' => 0.0021 },
         { 'label' => 'AI-Generated',
           'ai_assistance_score' => 0.9959831237792969,
           'confidence' => 'High',
           'start_index' => 4737,
           'end_index' => 5202,
           'word_count' => 72,
           'token_length' => 94,
           'is_humanized' => false,
           'humanizer_score' => 0.0 }],
      'dashboard_link' => 'https://www.pangram.com/history/7980768b-0b15-4d42-ad62-30ba8cf0e92f' }
  end
  let(:timestamp) { 5.minutes.ago.to_i }

  let!(:live_article) do
    create(:article, title: '3M_contamination_of_Minnesota_groundwater',
                     mw_page_id: 68907377)
  end
  # https://en.wikipedia.org/w/index.php?title=3M_contamination_of_Minnesota_groundwater&diff=prev&oldid=https://en.wikipedia.org/w/index.php?title=3M_contamination_of_Minnesota_groundwater&diff=prev&oldid=1315795891
  let(:live_article_revision_id) { 1315795891 }

  describe 'routing AI alerts' do
    subject(:check) { described_class.new(attrs) }

    let(:attrs) do
      { 'mw_rev_id' => live_article_revision_id, 'wiki_id' => en_wiki.id,
        'article_id' => live_article.id, 'course_id' => course.id, 'user_id' => user.id,
        'revision_timestamp' => timestamp }
    end
    let(:parent_id) { live_article_revision_id - 1 }
    let(:evidence) do
      { preexisting: true, source: 'same_page', references: [], before_course: false,
        windows: [{ coverage: 0.92 }, { coverage: nil }] }
    end

    before do
      plaintext = instance_double(GetRevisionPlaintext, article_title: 'Lake',
                                                       from_rev: parent_id, plain_text: 'a' * 510)
      allow(GetRevisionPlaintext).to receive(:new).and_return(plaintext)
      simplified_pangram_response['windows'][1]['ai_assistance_score'] = 0.9
      allow_any_instance_of(PangramApi).to receive(:inference)
        .and_return(simplified_pangram_response)
      allow(ClassifyPreexistingAiText).to receive(:new)
        .and_return(instance_double(ClassifyPreexistingAiText, result: evidence))
      allow(AiEditAlertMailer).to receive(:send_emails)
    end

    it 'checks only windows strictly above the alert threshold and keeps text out of storage' do
      check
      expect(ClassifyPreexistingAiText).to have_received(:new).with(
        wiki: en_wiki, page_title: 'Lake', parent_rev_id: parent_id,
        page_id: live_article.mw_page_id, rev_time: Time.zone.at(timestamp),
        user_id: user.id, course_id: course.id, course_start: course.start,
        flagged_texts: ['first window', 'third window']
      )
      expect(RevisionAiScore.last.details['windows'].first).not_to have_key('text')
      expect(AiEditAlert.last.details.to_s).not_to include('first window')
    end

    it 'routes a real match without fetching an unchanged parent revision twice' do
      allow(ClassifyPreexistingAiText).to receive(:new).and_call_original
      text = 'The river rises in the northern hills and flows south to the sea.'
      simplified_pangram_response['windows'].first['text'] = text
      expect(GetRevisionPlaintext).to receive(:new).with(parent_id, en_wiki, diff_mode: false)
        .once.and_return(instance_double(GetRevisionPlaintext, plain_text: text))
      page = { 'pageid' => live_article.mw_page_id, 'revisions' => [{ 'revid' => parent_id }] }
      response = instance_double(MediawikiApi::Response, data: { 'pages' => { '1' => page } })
      allow_any_instance_of(WikiApi).to receive(:query).and_return(response)

      expect { check }.to change(PreexistingAiTextAlert, :count).by(1)
      details = PreexistingAiTextAlert.last.details
      expect(details[:preexisting_text]).to include(
        before_course: true, source: 'same_page', course_start_revisions: { 'Lake' => parent_id },
        windows: [{ coverage: 1.0 }, { coverage: nil }]
      )
      expect(details.to_s).not_to include(text)
      expect(AiEditAlertMailer).not_to have_received(:send_emails)
    end

    it 'records an admin-only alert without any mail when the text predates the course' do
      evidence[:before_course] = true
      check
      alert = PreexistingAiTextAlert.last
      expect(alert.details[:preexisting_text]).to eq(evidence)
      expect(alert.pangram_url).to eq(simplified_pangram_response['dashboard_link'])
      expect(alert.page_type).to eq(:mainspace)
      expect(alert.email_sent_at).to be_nil
      expect(Alert.nonprivate).to be_empty
      expect(AiEditAlert.count).to eq(0)
      expect(AiEditAlertMailer).not_to have_received(:send_emails)
    end

    it 'silences a same-page match after an earlier emailed alert in this course' do
      prior = AiEditAlert.create!(course:, article: live_article, revision_id: parent_id,
                                  email_sent_at: 1.hour.ago)
      check
      expect(ClassifyPreexistingAiText).to have_received(:new)
        .with(hash_including(course_start: nil))
      expect(PreexistingAiTextAlert.last.prior_alert_id_for_page).to eq(prior.id)
      expect(AiEditAlertMailer).not_to have_received(:send_emails)
    end

    context 'when the earlier ordinary alert sent no email' do
      let(:user) { create(:user, email: 'student@example.com') }
      let!(:prior) do
        create(:ai_edit_alert, course:, user:, article: live_article, revision_id: parent_id,
                               details: { article_title: 'Lake' })
      end

      before do
        allow(AiEditAlertMailer).to receive(:send_emails).and_call_original
        allow(Features).to receive(:email?).and_return(true)
      end

      it 'sends the first eligible email after a private course becomes public' do
        course.update!(private: true)
        prior.send_alert_emails
        expect(prior.reload.email_sent_at).to be_nil
        course.update!(private: false)

        expect { check }.to change(ActionMailer::Base.deliveries, :size).by(1)
        expect(ClassifyPreexistingAiText).to have_received(:new)
          .with(hash_including(course_start: course.start))
      end

      it 'sends the next alert if delivery of the earlier one failed' do
        delivery = instance_double(ActionMailer::MessageDelivery)
        allow(AiEditAlertMailer).to receive(:email).and_call_original
        allow(AiEditAlertMailer).to receive(:email).with(prior).and_return(delivery)
        allow(delivery).to receive(:deliver_now).and_raise(Net::ReadTimeout)
        expect { prior.send_alert_emails }.to raise_error(Net::ReadTimeout)
        expect(prior.reload.email_sent_at).to be_nil

        expect { check }.to change(ActionMailer::Base.deliveries, :size).by(1)
      end

      it 'sends the first eligible email after outgoing mail is enabled' do
        allow(Features).to receive(:email?).and_return(false)
        prior.send_alert_emails
        expect(prior.reload.email_sent_at).to be_nil
        allow(Features).to receive(:email?).and_return(true)

        expect { check }.to change(ActionMailer::Base.deliveries, :size).by(1)
      end

      it 'still silences text that was present at course start' do
        evidence[:before_course] = true
        expect { check }.to change(PreexistingAiTextAlert, :count).by(1)
        expect(ClassifyPreexistingAiText).to have_received(:new)
          .with(hash_including(course_start: course.start))
      end
    end

    context 'when the only earlier page alert is silent' do
      let!(:silent) do
        PreexistingAiTextAlert.create!(course:, article: live_article, revision_id: parent_id)
      end

      it 'keeps the normal email for a match that postdates the course start' do
        check
        expect(ClassifyPreexistingAiText).to have_received(:new)
          .with(hash_including(course_start: course.start))
        alert = AiEditAlert.last
        expect(alert.details[:prior_alert_for_preexisting_text]).to eq(silent.id)
        expect(AiEditAlertMailer).to have_received(:send_emails).with(alert)
      end

      it 'silences a match that predates the course start' do
        evidence[:before_course] = true
        expect { check }.to change(PreexistingAiTextAlert, :count).by(1)
        expect(PreexistingAiTextAlert.last.prior_alert_id_for_page).to eq(silent.id)
        expect(AiEditAlertMailer).not_to have_received(:send_emails)
      end
    end

    it 'silences a same-page match when an emailed alert precedes the latest silent one' do
      AiEditAlert.create!(course:, article: live_article, revision_id: parent_id - 1,
                          email_sent_at: 1.hour.ago)
      silent = PreexistingAiTextAlert.create!(course:, article: live_article,
                                              revision_id: parent_id)
      check
      expect(ClassifyPreexistingAiText).to have_received(:new)
        .with(hash_including(course_start: nil))
      expect(PreexistingAiTextAlert.last.prior_alert_id_for_page).to eq(silent.id)
      expect(AiEditAlertMailer).not_to have_received(:send_emails)
    end

    [AiEditAlert, PreexistingAiTextAlert].each do |type|
      it "skips classification and alerting for a revision with an existing #{type}" do
        type.create!(revision_id: live_article_revision_id)
        expect { check }.not_to change(Alert, :count)
        expect(ClassifyPreexistingAiText).not_to have_received(:new)
      end
    end

    it 'keeps the normal email for a first same-page match during the term' do
      create(:ai_edit_alert, article: live_article, revision_id: parent_id,
                             email_sent_at: 1.hour.ago)
      create(:ai_edit_alert, course:, article: live_article,
                             revision_id: live_article_revision_id + 1, email_sent_at: 1.hour.ago)
      check
      expect(AiEditAlertMailer).to have_received(:send_emails).with(AiEditAlert.last)
      expect(AiEditAlert.last.details[:preexisting_text]).to eq(evidence)
    end

    it 'keeps the existing email for a copy even after a page alert' do
      evidence[:source] = 'other_article'
      create(:ai_edit_alert, course:, article: live_article, revision_id: parent_id,
                             email_sent_at: 1.hour.ago)
      check
      expect(AiEditAlertMailer).to have_received(:send_emails).with(AiEditAlert.last)
      expect(AiEditAlert.last.details[:preexisting_text]).to eq(evidence)
    end

    it 'uses a previous silent alert as page context only for a new-text alert' do
      evidence.merge!(source: nil, preexisting: false)
      prior = PreexistingAiTextAlert.create!(course:, user:, article: live_article,
                                              revision_id: parent_id, created_at: 2.days.ago)
      check
      alert = AiEditAlert.last
      expect(alert.details[:prior_alert_for_preexisting_text]).to eq(prior.id)
      expect(alert.prior_alert_id_for_page).to be_nil
      expect(alert.prior_alert_id_for_user).to be_nil
      expect(alert.details[:prior_mainspace_alerts]).to eq(0)
      expect(AiEditAlertMailer).to have_received(:send_emails).with(alert)
    end

    it 'links the latest earlier silent match even after an ordinary page alert' do
      evidence.merge!(source: nil, preexisting: false)
      page = { course:, article: live_article }
      silent = PreexistingAiTextAlert.create!(**page, revision_id: parent_id - 1)
      PreexistingAiTextAlert.create!(**page, revision_id: parent_id - 2)
      PreexistingAiTextAlert.create!(**page, revision_id: live_article_revision_id + 1)
      ordinary = AiEditAlert.create!(**page, revision_id: parent_id)

      check
      alert = AiEditAlert.last
      expect(alert.prior_alert_id_for_page).to eq(ordinary.id)
      expect(alert.details[:prior_alert_for_preexisting_text]).to eq(silent.id)
      expect(AiEditAlertMailer).to have_received(:send_emails).with(alert)
    end

    it 'reports a failed classification and still generates the normal email' do
      error = Faraday::TimeoutError.new
      allow(ClassifyPreexistingAiText).to receive(:new).and_raise(error)
      expect(Sentry).to receive(:capture_exception).with(error, hash_including(:extra))
      check
      expect(AiEditAlertMailer).to have_received(:send_emails).with(AiEditAlert.last)
      expect(AiEditAlert.last.details).not_to have_key(:preexisting_text)
    end

    it 'does not classify an old revision' do
      attrs['revision_timestamp'] = 8.days.ago.to_i
      check
      expect(ClassifyPreexistingAiText).not_to have_received(:new)
    end

    it 'does not classify below the alert threshold' do
      simplified_pangram_response['windows'].each { |window| window['ai_assistance_score'] = 0.9 }
      check
      expect(ClassifyPreexistingAiText).not_to have_received(:new)
    end
  end

  context 'when it is the first revision' do
    # https://en.wikipedia.org/w/index.php?title=User:Resekorynta/Evaluate_an_Article&oldid=1315967896
    let!(:sandbox_article) do
      create(:article, namespace: Article::Namespaces::USER,
                       title: 'Resekorynta/Evaluate_an_Article',
                       mw_page_id: 81301594)
    end
    let(:sandbox_creation_revision_id) { 1315967896 }

    it 'fetches the page HTML and checks based on that' do
      expect(AiEditAlert.count).to eq(0)
      expect_any_instance_of(GetRevisionPlaintext).to receive(:fetch_parent_revision_id)
                                                  .and_call_original
      expect_any_instance_of(GetRevisionPlaintext).to receive(:fetch_revision_html)
                                                  .and_call_original
      expect_any_instance_of(GetRevisionPlaintext).to receive(:generate_plaintext_from_html)
                                                  .and_call_original
      expect_any_instance_of(described_class).to receive(:fetch_pangram_inference).and_call_original
      expect_any_instance_of(described_class).to receive(:generate_alert).and_call_original
      expect_any_instance_of(PangramApi).to receive(:inference)
                                        .and_return(simplified_pangram_response)
      VCR.use_cassette 'pangram' do
        described_class.new(
          { 'mw_rev_id' => sandbox_creation_revision_id,
           'wiki_id' => en_wiki.id,
           'article_id' => sandbox_article.id,
           'course_id' => course.id,
           'user_id' => user.id,
           'revision_timestamp' => timestamp }
        )
      end
      expect(AiEditAlert.count).to eq(1)
      expect(AiEditAlert.last.article_id).to eq(sandbox_article.id)

      expect(RevisionAiScore.count).to eq(1)
      expect(RevisionAiScore.last.article_id).to eq(sandbox_article.id)
      expect(RevisionAiScore.last.details).to eq(stored_simplified_pangram_response)
      expect(RevisionAiScore.last.check_type).to eq('Pangram 4')
      expect(RevisionAiScore.last.check_origin).to eq('course_update')
    end
  end

  context 'when there is a parent revision' do
    it 'fetches the diff table and checks based on that' do
      expect(AiEditAlert.count).to eq(0)
      expect_any_instance_of(GetRevisionPlaintext).to receive(:fetch_parent_revision_id)
                                                  .and_call_original
      expect_any_instance_of(GetRevisionPlaintext).to receive(:fetch_diff_table)
                                                  .and_call_original
      expect_any_instance_of(GetRevisionPlaintext).to receive(:generate_wikitext_from_diff_table)
                                                  .and_call_original
      expect_any_instance_of(GetRevisionPlaintext).to receive(:fetch_parsed_changed_wikitext)
                                                  .and_call_original
      expect_any_instance_of(described_class).to receive(:fetch_pangram_inference).and_call_original
      expect_any_instance_of(described_class).to receive(:generate_alert).and_call_original
      expect_any_instance_of(PangramApi).to receive(:inference)
                                        .and_return(simplified_pangram_response)
      VCR.use_cassette 'pangram_2' do
        described_class.new(
          { 'mw_rev_id' => live_article_revision_id,
            'wiki_id' => en_wiki.id,
            'article_id' => live_article.id,
            'course_id' => course.id,
            'user_id' => user.id,
            'revision_timestamp' => timestamp }
        )
      end
      expect(AiEditAlert.count).to eq(1)
      expect(AiEditAlert.last.article_id).to eq(live_article.id)

      expect(RevisionAiScore.count).to eq(1)
      expect(RevisionAiScore.last.article_id).to eq(live_article.id)
      expect(RevisionAiScore.last.avg_ai_likelihood).to be_between(0, 1)
      expect(RevisionAiScore.last.max_ai_likelihood).to eq(1.0)
      expect(RevisionAiScore.last.details).to eq(stored_simplified_pangram_response)
      expect(RevisionAiScore.last.check_type).to eq('Pangram 4')
      expect(RevisionAiScore.last.check_origin).to eq('course_update')
    end
  end

  context 'when there are prior alerts for the same page and user' do
    let!(:prior_page_alert) { create(:ai_edit_alert, course:, article: live_article) }
    let!(:prior_user_alert) { create(:ai_edit_alert, course:, user:, created_at: 2.days.ago) }

    it 'records prior alert IDs in the new alert details' do
      expect_any_instance_of(PangramApi).to receive(:inference)
                                        .and_return(simplified_pangram_response)
      VCR.use_cassette 'pangram_2' do
        described_class.new(
          { 'mw_rev_id' => live_article_revision_id,
            'wiki_id' => en_wiki.id,
            'article_id' => live_article.id,
            'course_id' => course.id,
            'user_id' => user.id,
            'revision_timestamp' => timestamp }
        )
      end
      new_alert = AiEditAlert.last
      expect(new_alert.details[:prior_alert_for_page]).to eq(prior_page_alert.id)
      expect(new_alert.details[:prior_alert_for_user]).to eq(prior_user_alert.id)
    end
  end

  context 'when the revision more than 2 weeks old' do
    let(:timestamp) { 15.days.ago.to_i }

    it 'does not create an alert' do
      expect_any_instance_of(PangramApi).to receive(:inference)
                                        .and_return(simplified_pangram_response)
      VCR.use_cassette 'pangram_2' do
        described_class.new(
          { 'mw_rev_id' => live_article_revision_id,
           'wiki_id' => en_wiki.id,
           'article_id' => live_article.id,
           'course_id' => course.id,
           'user_id' => user.id,
           'revision_timestamp' => timestamp }
        )
      end
      expect(AiEditAlert.count).to eq(0)
    end
  end

  context 'when the revision is missing or deleted' do
    let(:missing_revision_id) { 999999999999 }
    let(:article) { create(:article) }

    it 'logs a message to Sentry and exits gracefully' do
      expect(Sentry).to receive(:capture_message)
        .with("WikiApi::ArticleContent: revision #{missing_revision_id} missing or deleted")
      expect_any_instance_of(GetRevisionPlaintext).not_to receive(:fetch_diff_table)
      expect_any_instance_of(GetRevisionPlaintext).not_to receive(:fetch_revision_html)

      VCR.use_cassette 'pangram_missing_revision' do
        described_class.new(
          { 'mw_rev_id' => missing_revision_id,
           'wiki_id' => en_wiki.id,
           'article_id' => article.id,
           'course_id' => course.id,
           'user_id' => user.id,
           'revision_timestamp' => timestamp }
        )
      end
    end
  end

  context 'when the revision was already checked' do
    let!(:live_article) do
      create(:article, title: '3M_contamination_of_Minnesota_groundwater',
                       mw_page_id: 68907377)
    end
    let!(:revision_ai_score) do
      create(:revision_ai_score, revision_id: live_article_revision_id,
             wiki_id: en_wiki.id, course:, user:, article: live_article,
             details: stored_simplified_pangram_response, avg_ai_likelihood: 0.5,
             check_origin: RevisionAiScore::COURSE_UPDATE_ORIGIN)
    end
    let(:attrs) do
      { 'mw_rev_id' => live_article_revision_id,
        'wiki_id' => en_wiki.id,
        'article_id' => live_article.id,
        'course_id' => course.id,
        'user_id' => user.id,
        'revision_timestamp' => timestamp }
    end

    it 'returns prematurely if the record is found' do
      expect_any_instance_of(described_class).not_to receive(:check)

      described_class.new(
        { 'mw_rev_id' => live_article_revision_id,
         'wiki_id' => en_wiki.id,
         'article_id' => live_article.id,
         'course_id' => course.id,
         'user_id' => user.id,
         'revision_timestamp' => timestamp }
      )
    end

    it 'checks the revision again if nil avg_ai_likelihood' do
      revision_ai_score.update(avg_ai_likelihood: nil)
      expect_any_instance_of(GetRevisionPlaintext).to receive(:fetch_parent_revision_id)
                                                  .and_call_original
      expect_any_instance_of(GetRevisionPlaintext).to receive(:fetch_diff_table).and_call_original
      expect_any_instance_of(GetRevisionPlaintext).to receive(:generate_wikitext_from_diff_table)
                                                  .and_call_original
      expect_any_instance_of(GetRevisionPlaintext).to receive(:fetch_parsed_changed_wikitext)
                                                  .and_call_original
      expect_any_instance_of(described_class).to receive(:fetch_pangram_inference).and_call_original
      expect_any_instance_of(described_class).to receive(:generate_alert).and_call_original
      expect_any_instance_of(PangramApi).to receive(:inference)
                                        .and_return(simplified_pangram_response)

      VCR.use_cassette 'pangram_2' do
        described_class.new(
          { 'mw_rev_id' => live_article_revision_id,
           'wiki_id' => en_wiki.id,
           'article_id' => live_article.id,
           'course_id' => course.id,
           'user_id' => user.id,
           'revision_timestamp' => timestamp }
        )
      end

      expect(RevisionAiScore.count).to eq(2)
      expect(RevisionAiScore.last.avg_ai_likelihood).not_to be_nil
    end

    it 'still counts as checked when the row is from an earlier detector' do
      revision_ai_score.update(check_type: RevisionAiScore::PANGRAM_V3_KEY)
      expect_any_instance_of(described_class).not_to receive(:check)

      described_class.new(attrs)
    end

    it 'still counts as checked when the row predates the check_origin field' do
      revision_ai_score.update(check_origin: nil)
      expect_any_instance_of(described_class).not_to receive(:check)

      described_class.new(attrs)
    end

    it 'ignores a detector comparison row, which production never scored' do
      revision_ai_score.update(check_origin: RevisionAiScore::DETECTOR_COMPARISON_ORIGIN)
      expect_any_instance_of(described_class).to receive(:check)

      described_class.new(attrs)
    end

    it 'ignores an admin AI tools row' do
      revision_ai_score.update(check_origin: RevisionAiScore::AI_TOOL_ORIGIN)
      expect_any_instance_of(described_class).to receive(:check)

      described_class.new(attrs)
    end
  end

  context 'when the detector call fails' do
    let(:attrs) do
      { 'mw_rev_id' => live_article_revision_id,
        'wiki_id' => en_wiki.id,
        'article_id' => live_article.id,
        'course_id' => course.id,
        'user_id' => user.id,
        'revision_timestamp' => timestamp }
    end

    it 'records the failure without retrying a request the API refused' do
      expect_any_instance_of(PangramApi).to receive(:inference)
        .and_raise(PangramApi::RequestError.new(402, 'out of credit'))

      VCR.use_cassette 'pangram_2' do
        expect { described_class.new(attrs) }.not_to raise_error
      end

      score = RevisionAiScore.last
      expect(score.avg_ai_likelihood).to be_nil
      expect(score.check_type).to eq('Pangram 4')
      expect(score.check_origin).to eq('course_update')
      expect(score.details['error']).to eq('PangramApi::RequestError')
    end

    it 'records the failure without retrying a task the API failed' do
      expect_any_instance_of(PangramApi).to receive(:inference)
        .and_raise(PangramApi::TaskFailed, 'task 1 failed')

      VCR.use_cassette 'pangram_2' do
        expect { described_class.new(attrs) }.not_to raise_error
      end

      expect(RevisionAiScore.last.details['error']).to eq('PangramApi::TaskFailed')
    end

    it 're-raises a timeout so the worker retries it' do
      expect_any_instance_of(PangramApi).to receive(:inference)
        .and_raise(PangramApi::TaskTimeout, 'task 1 unfinished after 60s')

      VCR.use_cassette 'pangram_2' do
        expect { described_class.new(attrs) }.to raise_error(PangramApi::TaskTimeout)
      end

      expect(RevisionAiScore.last.avg_ai_likelihood).to be_nil
    end

    it 're-raises a server error so the worker retries it' do
      expect_any_instance_of(PangramApi).to receive(:inference)
        .and_raise(PangramApi::RequestError.new(503, 'unavailable'))

      VCR.use_cassette 'pangram_2' do
        expect { described_class.new(attrs) }.to raise_error(PangramApi::RequestError)
      end

      expect(RevisionAiScore.last.avg_ai_likelihood).to be_nil
    end

    it 'does not generate an alert' do
      expect_any_instance_of(PangramApi).to receive(:inference)
        .and_raise(PangramApi::RequestError.new(402, 'out of credit'))

      VCR.use_cassette 'pangram_2' do
        described_class.new(attrs)
      end

      expect(AiEditAlert.count).to eq(0)
    end

    it 'updates the one failed row rather than adding another' do
      allow_any_instance_of(PangramApi).to receive(:inference)
        .and_raise(PangramApi::RequestError.new(402, 'out of credit'))

      VCR.use_cassette 'pangram_2' do
        described_class.new(attrs)
        described_class.new(attrs)
      end

      expect(RevisionAiScore.count).to eq(1)
    end

    it 'leaves the revision open to a later successful check' do
      allow_any_instance_of(PangramApi).to receive(:inference)
        .and_raise(PangramApi::RequestError.new(402, 'out of credit'))

      VCR.use_cassette 'pangram_2' do
        described_class.new(attrs)

        allow_any_instance_of(PangramApi).to receive(:inference)
          .and_return(simplified_pangram_response)
        described_class.new(attrs)
      end

      expect(RevisionAiScore.where.not(avg_ai_likelihood: nil).count).to eq(1)
    end

    it 'scores over the failure row rather than adding a second row' do
      allow_any_instance_of(PangramApi).to receive(:inference)
        .and_raise(PangramApi::TaskTimeout, 'task 1 unfinished after 60s')

      VCR.use_cassette 'pangram_2' do
        expect { described_class.new(attrs) }.to raise_error(PangramApi::TaskTimeout)

        allow_any_instance_of(PangramApi).to receive(:inference)
          .and_return(simplified_pangram_response)
        described_class.new(attrs)
      end

      expect(RevisionAiScore.count).to eq(1)
      expect(RevisionAiScore.last.avg_ai_likelihood).not_to be_nil
    end

    it 're-raises a rate limit so the worker retries it' do
      expect_any_instance_of(PangramApi).to receive(:inference)
        .and_raise(PangramApi::RequestError.new(429, 'too many requests'))

      VCR.use_cassette 'pangram_2' do
        expect { described_class.new(attrs) }.to raise_error(PangramApi::RequestError)
      end
    end

    it 're-raises a request timeout so the worker retries it' do
      expect_any_instance_of(PangramApi).to receive(:inference)
        .and_raise(PangramApi::RequestError.new(408, 'request timeout'))

      VCR.use_cassette 'pangram_2' do
        expect { described_class.new(attrs) }.to raise_error(PangramApi::RequestError)
      end
    end

    it 'reports a terminal failure to Sentry, which nothing else would surface' do
      expect_any_instance_of(PangramApi).to receive(:inference)
        .and_raise(PangramApi::RequestError.new(402, 'out of credit'))
      expect(Sentry).to receive(:capture_exception)
        .with(instance_of(PangramApi::RequestError), hash_including(level: 'warning'))

      VCR.use_cassette 'pangram_2' do
        described_class.new(attrs)
      end
    end

    it 'does not report a retryable failure to Sentry, which Sidekiq reports' do
      expect_any_instance_of(PangramApi).to receive(:inference)
        .and_raise(PangramApi::RequestError.new(503, 'unavailable'))
      expect(Sentry).not_to receive(:capture_exception)

      VCR.use_cassette 'pangram_2' do
        expect { described_class.new(attrs) }.to raise_error(PangramApi::RequestError)
      end
    end
  end

  context 'when the revision has empty plain text' do
    let!(:article) do
      create(:article, title: 'محمد_أمين_الطرابلسي/sandbox3',
                       mw_page_id: 76107536)
    end
    let(:revision_id) { 1318180742 }

    it 'does not fail' do
      VCR.use_cassette 'pangram_empty_plain_text' do
        expect_any_instance_of(described_class).not_to receive(:fetch_pangram_inference)

        described_class.new(
          { 'mw_rev_id' => revision_id,
           'wiki_id' => en_wiki.id,
           'article_id' => article.id,
           'course_id' => course.id,
           'user_id' => user.id,
           'revision_timestamp' => timestamp }
        )
      end
    end
  end
end
