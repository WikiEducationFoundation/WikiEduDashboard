# frozen_string_literal: true

require 'rails_helper'

describe HallucinationChecksController, type: :request do
  let(:admin) { create(:admin) }
  let(:user) { create(:user) }
  # Recorded from the live API on 2026-12-01, shortened. IDs start at 0.
  let(:result) do
    { 'version' => 2,
      'bibliographic_citations' => [
        { 'id' => 0, 'text' => '[1] Whitfield, Margaret (2011). The Bridge Builders of San ' \
                               'Francisco Bay. Stanford University Press.',
          'citation_type' => 'formally_verifiable',
          'citation_exists' => { 'score' => 0.62, 'status' => 'fake',
                                 'justification' => 'The citation appears to be fabricated.',
                                 'hallucination_label' => nil,
                                 'hallucination_explanation' => nil },
          'ai_scan' => { 'predicted_class' => 'human', 'score' => 0.9999963 },
          'claim_reference' => { 'has_reference' => true } }
      ],
      'claims' => [
        { 'id' => 0, 'bibliographic_citation_ids' => [0], 'claim_type' => 'cited',
          'text' => 'The Golden Gate Bridge opened to traffic in 1937.[1]',
          'agree_with_citation' => { 'stance' => 'neutral',
                                     'justification' => 'Source discusses the Bay Bridge.' },
          'is_cited_in_bibliography' => { 'score' => 1, 'check_worthy' => true,
                                          'is_cited' => true } }
      ],
      'sources' => [
        { 'id' => 0, 'citation_id' => 0, 'claim_id' => nil, 'sourcerer_name' => 'exa_ai_search',
          'title' => 'Construction of San Francisco Bay Bridge',
          'url' => 'https://www.greatbigcanvas.com/view/construction-of-san-francisco-bay-bridge',
          'stance' => nil }
      ] }
  end

  describe 'POST /ai_tools/hallucination_checks' do
    before { allow(HallucinationCheckWorker).to receive(:perform_async) }

    it 'queues a check and redirects an admin to its page' do
      login_as(admin)
      post '/ai_tools/hallucination_checks', params: { plain_text: 'Text. [1] Source.' }

      check = HallucinationCheck.last
      expect(response).to redirect_to("/ai_tools/hallucination_checks/#{check.id}")
      expect(check.requester).to eq(admin)
    end

    it 'shows the error on the AI tools page when the URL is unsupported' do
      login_as(admin)
      post '/ai_tools/hallucination_checks',
           params: { article_or_diff_url: 'https://example.com/x' }

      expect(response).to have_http_status(:unprocessable_content)
      expect(response.body).to include('Unsupported URL: https://example.com/x')
      expect(HallucinationCheck.count).to eq(0)
    end

    it 'refuses non-admins' do
      login_as(user)
      post '/ai_tools/hallucination_checks', params: { plain_text: 'Text.' }

      expect(response).to have_http_status(:unauthorized)
      expect(HallucinationCheck.count).to eq(0)
    end
  end

  describe 'GET /ai_tools/hallucination_checks/:id' do
    it 'refreshes while the check is queued' do
      check = HallucinationCheck.create!(document: 'Text.', requester: admin)
      login_as(admin)
      get "/ai_tools/hallucination_checks/#{check.id}"

      expect(response.body).to match(/http-equiv=.refresh./)
      expect(response.body).to include('Status: queued')
    end

    it 'shows the citations, claims and sources of a finished check' do
      check = HallucinationCheck.create!(document: 'Text.', requester: admin, result:,
                                         status: HallucinationCheck::COMPLETE,
                                         word_count: 100, reference_count: 1)
      login_as(admin)
      get "/ai_tools/hallucination_checks/#{check.id}"

      expect(response.body).not_to match(/http-equiv=.refresh./)
      expect(response.body).to include('Estimated credits: 800')
      expect(response.body).to include('fake: 1')
      expect(response.body).to include('The citation appears to be fabricated.')
      expect(response.body).to include('neutral: 1')
      expect(response.body).to include('Source discusses the Bay Bridge.')
      expect(response.body)
        .to include('href="https://www.greatbigcanvas.com/view/construction-of-san-francisco')
    end

    it 'shows the error of a failed check' do
      check = HallucinationCheck.create!(document: 'Text.', requester: admin,
                                         status: HallucinationCheck::FAILED,
                                         error: 'GPTZero API returned HTTP 429')
      login_as(admin)
      get "/ai_tools/hallucination_checks/#{check.id}"

      expect(response.body).to include('GPTZero API returned HTTP 429')
    end

    it 'stops refreshing a check whose job was lost' do
      check = HallucinationCheck.create!(document: 'Text.', requester: admin,
                                         status: HallucinationCheck::RUNNING,
                                         started_at: 1.hour.ago)
      login_as(admin)
      get "/ai_tools/hallucination_checks/#{check.id}"

      expect(response.body).not_to match(/http-equiv=.refresh./)
      expect(response.body).to include('Status: lost')
    end

    it 'links only web URLs among the sources GPTZero found' do
      sources = [
        { 'id' => 0, 'claim_id' => 0, 'title' => 'Web page', 'url' => 'https://example.com/a' },
        { 'id' => 1, 'claim_id' => 0, 'title' => 'Script', 'url' => 'javascript:alert(1)' }
      ]
      check = HallucinationCheck.create!(document: 'Text.', requester: admin,
                                         status: HallucinationCheck::COMPLETE,
                                         result: { 'claims' => [{ 'id' => 0, 'text' => 'Claim.' }],
                                                   'sources' => sources })
      login_as(admin)
      get "/ai_tools/hallucination_checks/#{check.id}"

      expect(response.body).to include('href="https://example.com/a"')
      expect(response.body).to include('Script')
      expect(response.body).not_to include('javascript:')
    end
  end
end
