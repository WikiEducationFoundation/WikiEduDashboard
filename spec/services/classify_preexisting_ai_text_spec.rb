# frozen_string_literal: true

require 'rails_helper'

describe ClassifyPreexistingAiText do
  let(:wiki) { Wiki.get_or_create(language: 'en', project: 'wikipedia') }
  let(:user) { create(:user, username: 'Student') }
  let(:course) { create(:course) }
  let(:rev_time) { Time.zone.parse('2026-10-01 12:00') }
  let(:old_text) do
    'The river rises in the northern hills and flows south for about two hundred ' \
      'kilometres before it reaches the sea near the old harbour town.'
  end
  let(:new_text) do
    'Local fishermen have relied on its estuary for centuries, and a cannery opened ' \
      'on the eastern bank in the early twentieth century to process their catch.'
  end
  # Plain text of each revision the service fetches, by revision id.
  let(:revision_texts) { {} }
  let(:wiki_api) { instance_double(WikiApi) }
  let(:searches) { [] }
  let(:page_id) { 1 }
  let(:moved_title) { nil }
  let(:moved_page_id) { nil }

  before do
    allow(GetRevisionPlaintext).to receive(:new) do |rev_id, _wiki, **_opts|
      instance_double(GetRevisionPlaintext, plain_text: revision_texts.fetch(rev_id, ''))
    end
    allow(WikiApi).to receive(:new).and_return(wiki_api)
    allow(wiki_api).to receive(:query) do |params|
      if params[:list] == 'search'
        searches << params[:srsearch]
        hits = [{ 'title' => 'Other river' }]
        instance_double(MediawikiApi::Response, data: { 'search' => hits })
      elsif params[:pageids]
        pages = { '1' => { 'pageid' => 1, 'revisions' => [{ 'revid' => 50 }] } }
        instance_double(MediawikiApi::Response, data: { 'pages' => pages })
      else
        rev_id, page_id = params[:titles] == 'Other river' ? [300, 3] : [200, 2]
        page_id = moved_page_id if params[:titles] == moved_title
        pages = { page_id.to_s => { 'pageid' => page_id, 'revisions' => [{ 'revid' => rev_id }] } }
        instance_double(MediawikiApi::Response, data: { 'pages' => pages })
      end
    end
  end

  def classify(flagged_texts, page_title: 'User:Student/sandbox', parent_rev_id: 100, **options)
    described_class.new(wiki:, flagged_texts:, page_title:, page_id:, parent_rev_id:, rev_time:,
                        user_id: user.id, course_id: course.id, **options).result
  end

  it 'finds text that was on the page before the edit' do
    revision_texts[100] = "Some intro. #{old_text}"
    result = classify([old_text])
    expect(result[:preexisting]).to be(true)
    expect(result[:source]).to eq('same_page')
    expect(searches).to be_empty
  end

  it 'finds text copied from the assigned article into its sandbox' do
    create(:assignment, user:, course:, article_title: 'River',
                        sandbox_url: 'https://en.wikipedia.org/wiki/User:Student/River')
    revision_texts[200] = old_text
    result = classify([old_text], page_title: 'User:Student/River')
    expect(result[:preexisting]).to be(true)
    expect(result[:source]).to eq('other_article')
    expect(result[:references].pluck(:kind)).to eq(%w[same_page assigned_article])
  end

  it 'searches for an article the flagged text came from' do
    revision_texts[300] = old_text
    result = classify([old_text])
    expect(searches.size).to eq(1)
    expect(result[:source]).to eq('other_article')
    expect(result[:references].last).to include(kind: 'other_article', title: 'Other river')
  end

  it 'is not pre-existing when one flagged window is new text' do
    revision_texts[100] = old_text
    result = classify([old_text, new_text])
    expect(result[:preexisting]).to be(false)
    expect(result[:source]).to be_nil
    expect(result[:windows].pluck(:coverage)).to eq([1.0, 0.0])
  end

  it 'does not look at the page before a page creation' do
    result = classify([new_text], parent_rev_id: 0)
    expect(result[:references].pluck(:kind)).not_to include('same_page')
  end

  it 'is not pre-existing when nothing was flagged' do
    expect(classify([])).to include(preexisting: false, source: nil, references: [])
  end

  it 'decides on the windows long enough to measure, and reports every window in order' do
    revision_texts[100] = old_text
    result = classify(['', old_text, 'Too short.'])
    expect(result[:preexisting]).to be(true)
    expect(result[:windows].pluck(:coverage)).to eq([nil, 1.0, nil])
  end

  describe 'checking the course start' do
    before { revision_texts[100] = "#{old_text} #{new_text}" }

    it 'compares measurable windows with the same page id at the start of the course' do
      revision_texts[50] = old_text
      result = classify([old_text, 'Short.'], course_start: course.start)
      expect(wiki_api).to have_received(:query).with(hash_including(
        pageids: page_id, rvstart: course.start.utc.iso8601, rvdir: 'older'
      ))
      expect(result).to include(before_course: true,
                                course_start_revisions: { 'User:Student/sandbox' => 50 })
    end

    it 'requires every measurable window to match at course start' do
      revision_texts[50] = old_text
      result = classify([old_text, new_text], course_start: course.start)
      expect(result).to include(source: 'same_page', before_course: false)
    end

    it 'includes text from the assigned article as of course start' do
      create(:assignment, user:, course:, article_title: 'River',
                          sandbox_url: 'https://en.wikipedia.org/wiki/User:Student/River')
      revision_texts[200] = old_text
      result = classify([old_text], page_title: 'User:Student/River', course_start: course.start)
      expect(result).to include(source: 'same_page', before_course: true)
      expect(result[:course_start_revisions]).to include('River' => 200)
    end

    it 'ignores a more specific sandbox assignment on another wiki' do
      french = Wiki.get_or_create(language: 'fr', project: 'wikipedia')
      create(:assignment, user:, course:, wiki:, article_title: 'Other river')
      create(:assignment, user:, course:, wiki: french, article_title: 'Other river/Outline')
      revision_texts[200] = old_text
      revision_texts[300] = new_text

      result = classify([old_text], page_title: 'User:Student/Other_river/Outline',
                                    course_start: course.start)
      expect(result[:before_course]).to be(false)
      expect(result[:course_start_revisions]).to include('Other river' => 300)
    end

    %i[parent nested].each do |first|
      context "when the #{first} sandbox assignment was created first" do
        before do
          paths = { 'River' => 'River', 'Other river' => 'River/Other' }
          assignments = first == :parent ? paths.to_a : paths.to_a.reverse
          assignments.each do |title, path|
            create(:assignment, user:, course:, article_title: title,
                                sandbox_url: "https://en.wikipedia.org/wiki/User:Student/#{path}")
          end
          revision_texts[200] = old_text
          revision_texts[300] = new_text
        end

        %w[River/Other River/Other/Outline].each do |path|
          it "uses the nested assignment for #{path}" do
            result = classify([old_text], page_title: "User:Student/#{path}",
                                          course_start: course.start)
            expect(result[:course_start_revisions]).to include('Other river' => 300)
            expect(result[:before_course]).to be(false)
          end
        end
      end
    end

    it 'never checks a baseline at or after the edit' do
      expect(wiki_api).not_to receive(:query)
      expect(classify([old_text], course_start: rev_time)).not_to have_key(:before_course)
    end
  end

  context 'when the sandbox was later moved to the assigned article title' do
    let(:moved_title) { 'River' }
    let(:moved_page_id) { page_id }

    it 'also skips the moved article when checking the course start' do
      create(:assignment, user:, course:, article_title: 'River',
                          sandbox_url: 'https://en.wikipedia.org/wiki/User:Student/River')
      revision_texts[100] = revision_texts[200] = old_text
      result = classify([old_text], page_title: 'User:Student/River', course_start: course.start)
      expect(result[:before_course]).to be(false)
      expect(result[:course_start_revisions]).not_to have_key('River')
    end

    it 'does not compare the edit with its own page history' do
      create(:assignment, user:, course:, article_title: 'River',
                          sandbox_url: 'https://en.wikipedia.org/wiki/User:Student/River')
      revision_texts[200] = old_text
      result = classify([old_text], page_title: 'User:Student/River')
      expect(result[:references].pluck(:kind)).not_to include('assigned_article')
    end
  end
end
