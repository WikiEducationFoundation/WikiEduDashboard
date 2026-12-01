# frozen_string_literal: true

require 'rails_helper'
require "#{Rails.root}/lib/ai/wikitext_prose"

describe WikitextProse do
  it 'keeps the words a reader sees' do
    wikitext = "== Reception ==\n'''Aksum''' was a [[Kingdom of Aksum|kingdom]].<ref>{{cite book|" \
               "title=X}}</ref> {{citation needed}}\n[[File:Aksum.jpg|thumb|A stele]]\n" \
               '| founded = 100 AD'
    expect(described_class.words(wikitext)).to eq(%w[Aksum was a kingdom])
  end

  it 'counts the words of the second text that the first lacks' do
    expect(described_class.new_word_count('The war ended in 1918.',
                                          'The long war finally ended in 1918.')).to eq(2)
  end
end
