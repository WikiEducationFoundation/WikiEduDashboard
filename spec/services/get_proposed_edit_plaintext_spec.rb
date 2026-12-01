# frozen_string_literal: true

require 'rails_helper'

describe GetProposedEditPlaintext do
  let(:enwiki) { Wiki.get_or_create(language: 'en', project: 'wikipedia') }
  let(:added) { 'The strike ended in March 1903.' }
  let(:diff_html) do
    '<table><tr><td colspan="2" class="diff-lineno">Line 4:</td>' \
      '<td colspan="2" class="diff-lineno">Line 4:</td></tr>' \
      '<tr><td class="diff-empty"></td>' \
      "<td class=\"diff-addedline\"><div>#{added}</div></td></tr>" \
      '</table>'
  end

  it 'extracts the text an unsaved edit adds, diffed against the revision it edits' do
    content = instance_double(WikiApi::ArticleContent)
    allow(WikiApi::ArticleContent).to receive(:new).and_return(content)
    allow(content).to receive(:proposed_edit_diff).with(500, "Old.\n\n#{added}")
                                                  .and_return(diff_html:, title: 'Strike',
                                                              page_id: 9)
    allow(content).to receive(:parse_wikitext).with(added).and_return("<p>#{added}</p>")

    plaintext = described_class.new(500, "Old.\n\n#{added}", enwiki)

    expect(plaintext.plain_text).to eq(added)
    expect(plaintext.changed_wikitext).to eq(added)
    expect(plaintext.diff_extractor.changes.first).to include(kind: :new_line, line: 4)
  end
end
