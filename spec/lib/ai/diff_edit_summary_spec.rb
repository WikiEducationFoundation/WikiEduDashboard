# frozen_string_literal: true

require 'rails_helper'
require "#{Rails.root}/lib/ai/diff_edit_summary"
require "#{Rails.root}/lib/wiki_api/diff_wikitext_extractor"

describe DiffEditSummary do
  def summary(changes, deletions = [])
    described_class.new(instance_double(WikiApi::DiffWikitextExtractor, changes:, deletions:))
  end

  def change(kind, text, before: nil, line: 10, hunk: 1)
    { kind:, text:, before:, line:, hunk: }
  end

  let(:paragraph) { 'Stuffed toys can be made from [[yarn]]. [[Amigurumi]] is a Japanese craft.' }

  it 'calls new lines and inserted sentences an addition, all written by the edit' do
    edit = summary([change(:new_line, 'A new sentence here.'),
                    change(:inserted_sentences, 'Another one.', before: paragraph)])

    expect(edit.edit_type).to eq('addition')
    expect(edit.changed_fraction).to eq(1.0)
    expect(edit.replaced_text).to eq('')
  end

  it 'calls a rewritten line an edit, counting only the prose it changed' do
    rewritten = 'Stuffed toys are often made from yarn. Amigurumi is a Japanese craft.'
    edit = summary([change(:rewritten_line, rewritten, before: paragraph)])

    expect(edit.edit_type).to eq('edit')
    expect(edit.new_prose_words).to eq(2) # "are often"; the unlinked words are not new
    expect(edit.changed_fraction).to eq((2.0 / 12).round(3))
    expect(edit.replaced_text).to eq(paragraph)
  end

  it 'gives a link-only change no new prose' do
    unlinked = 'Stuffed toys can be made from yarn. Amigurumi is a Japanese craft.'
    edit = summary([change(:rewritten_line, unlinked, before: paragraph)])

    expect(edit.new_prose_words).to eq(0)
    expect(edit.changed_fraction).to eq(0.0)
  end

  it 'calls prose deleted and replaced in the same place an edit' do
    edit = summary([change(:new_line, 'An entirely different paragraph.', line: 12)],
                   [{ before: 'The old paragraph said something else.', line: 11, hunk: 1 }])

    expect(edit.edit_type).to eq('edit')
    expect(edit.replaced_text).to eq('The old paragraph said something else.')
  end

  it 'counts the places the edit added text' do
    edit = summary([change(:new_line, 'First.', hunk: 1), change(:new_line, 'Second.', hunk: 2)])
    expect(edit.hunk_count).to eq(2)
    expect(edit.first_changed_line).to eq(10)
  end
end
