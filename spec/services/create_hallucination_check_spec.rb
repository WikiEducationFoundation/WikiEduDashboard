# frozen_string_literal: true

require 'rails_helper'

describe CreateHallucinationCheck do
  let(:admin) { create(:admin) }
  let(:html) do
    '<p>Claim.<sup class="reference"><a href="#cite_note-1">[1]</a></sup></p>' \
      '<ol class="references"><li id="cite_note-1">Author. Title.</li></ol>'
  end

  before { allow(HallucinationCheckWorker).to receive(:perform_async) }

  it 'queues pasted text as given' do
    creator = described_class.new(requester: admin, plain_text: ' Some text. [1] A source. ')

    expect(creator.check.document).to eq('Some text. [1] A source.')
    expect(creator.check.word_count).to eq(5)
    expect(creator.check.reference_count).to be_nil
    expect(HallucinationCheckWorker).to have_received(:perform_async).with(creator.check.id)
  end

  it 'builds the document for a permanent link from the revision HTML with citations' do
    revision = instance_double(GetRevisionHtmlWithCitations, html:)
    allow(GetRevisionHtmlWithCitations).to receive(:new)
      .with(123, Wiki.default_wiki, diff_mode: false, from_rev: nil).and_return(revision)
    url = 'https://en.wikipedia.org/w/index.php?title=River&oldid=123'
    creator = described_class.new(requester: admin, url:)

    check = creator.check
    expect(check.document).to eq("Claim.[1]\n[1] Author. Title.")
    expect(check).to have_attributes(wiki: Wiki.default_wiki, mw_rev_id: 123, url:,
                                     word_count: 4, reference_count: 1, requester: admin)
  end

  it 'checks the latest revision of a page URL' do
    allow_any_instance_of(WikiApi::ArticleContent)
      .to receive(:latest_revision_id).with('River').and_return(456)
    revision = instance_double(GetRevisionHtmlWithCitations, html:)
    allow(GetRevisionHtmlWithCitations).to receive(:new)
      .with(456, Wiki.default_wiki, diff_mode: false, from_rev: nil).and_return(revision)

    creator = described_class.new(requester: admin, url: 'https://en.wikipedia.org/wiki/River')
    expect(creator.check.mw_rev_id).to eq(456)
  end

  it 'refuses a URL it cannot resolve' do
    creator = described_class.new(requester: admin, url: 'https://example.com/River')

    expect(creator.check).to be_nil
    expect(creator.error).to eq('Unsupported URL: https://example.com/River')
    expect(HallucinationCheckWorker).not_to have_received(:perform_async)
  end

  it 'refuses a revision with no text' do
    revision = instance_double(GetRevisionHtmlWithCitations, html: nil)
    allow(GetRevisionHtmlWithCitations).to receive(:new).and_return(revision)
    url = 'https://en.wikipedia.org/w/index.php?title=River&oldid=123'
    creator = described_class.new(requester: admin, url:)

    expect(creator.check).to be_nil
    expect(creator.error).to eq(described_class::NO_TEXT_ERROR)
  end

  it 'refuses an article whose references take the estimate over the limit' do
    # 4 words and 501 references: 200,416 credits.
    entries = Array.new(501) { |i| "<li id=\"cite_note-#{i}\">Source.</li>" }.join
    revision = instance_double(GetRevisionHtmlWithCitations,
                               html: "<p>Claim.</p><ol class=\"references\">#{entries}</ol>")
    allow(GetRevisionHtmlWithCitations).to receive(:new).and_return(revision)
    url = 'https://en.wikipedia.org/w/index.php?title=River&oldid=123'
    creator = described_class.new(requester: admin, url:)

    expect(creator.check).to be_nil
    expect(creator.error).to eq(described_class::OVER_LIMIT_ERROR)
    expect(HallucinationCheck.count).to eq(0)
    expect(HallucinationCheckWorker).not_to have_received(:perform_async)
  end

  it 'holds pasted text to the limit by its words alone' do
    words_at_limit = HallucinationCheck::MAX_ESTIMATED_CREDITS / HallucinationCheck::CREDITS_PER_WORD

    expect(described_class.new(requester: admin, plain_text: 'word ' * words_at_limit).check)
      .to be_present
    over = described_class.new(requester: admin, plain_text: 'word ' * (words_at_limit + 1))
    expect(over.check).to be_nil
    expect(over.error).to eq(described_class::OVER_LIMIT_ERROR)
  end
end
