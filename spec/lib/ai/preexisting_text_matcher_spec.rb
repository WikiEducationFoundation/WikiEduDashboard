# frozen_string_literal: true

require 'rails_helper'
require "#{Rails.root}/lib/ai/preexisting_text_matcher"

describe PreexistingTextMatcher do
  let(:old_paragraph) do
    'The river rises in the northern hills and flows south for about two hundred ' \
      'kilometres before it reaches the sea near the old harbour town.'
  end
  let(:new_paragraph) do
    'Local fishermen have relied on its estuary for centuries, and a cannery opened ' \
      'on the eastern bank in the early twentieth century to process their catch.'
  end

  it 'finds all of a text that is in the reference' do
    matcher = described_class.new('page' => "Intro sentence here. #{old_paragraph}")
    expect(matcher.coverage(old_paragraph)).to eq(1.0)
  end

  it 'finds none of a text that is not in the reference' do
    matcher = described_class.new('page' => old_paragraph)
    expect(matcher.coverage(new_paragraph)).to eq(0.0)
  end

  it 'ignores case and punctuation' do
    matcher = described_class.new('page' => old_paragraph.upcase.delete(','))
    expect(matcher.coverage(old_paragraph)).to eq(1.0)
  end

  it 'still finds most of a text with one word changed' do
    tweaked = old_paragraph.sub('about two hundred', 'roughly two hundred')
    matcher = described_class.new('page' => old_paragraph)
    expect(matcher.coverage(tweaked)).to be > 0.5
    expect(matcher.coverage(tweaked)).to be < 1.0
  end

  it 'measures the share of a mixed text that was already there' do
    matcher = described_class.new('page' => old_paragraph)
    mixed = "#{old_paragraph} #{new_paragraph}"
    old_words = old_paragraph.scan(/[[:alnum:]]+/).size
    expect(matcher.coverage(mixed)).to eq(old_words.fdiv(mixed.scan(/[[:alnum:]]+/).size))
  end

  it 'does not count short common phrases' do
    matcher = described_class.new('page' => 'It is located in the United States of America.')
    text = 'The company moved its offices to the United States in 1990, then grew quickly.'
    expect(matcher.coverage(text)).to eq(0.0)
  end

  it 'counts words found in either reference once, and reports each reference' do
    matcher = described_class.new('before' => old_paragraph, 'article' => new_paragraph)
    mixed = "#{old_paragraph} #{new_paragraph}"
    expect(matcher.coverage(mixed)).to eq(1.0)
    by_reference = matcher.coverage_by_reference(mixed)
    expect(by_reference['before'] + by_reference['article']).to be_within(0.001).of(1.0)
  end

  it 'gives no coverage for a text shorter than one run' do
    matcher = described_class.new('page' => old_paragraph)
    expect(matcher.coverage('The river rises')).to eq(0.0)
    expect(matcher.coverage_by_reference('The river rises')).to eq({})
  end

  it 'gives the character ranges of the text that was already there' do
    matcher = described_class.new('page' => old_paragraph)
    mixed = "#{new_paragraph} #{old_paragraph}"
    ranges = matcher.covered_ranges(mixed)
    expect(ranges.size).to eq(1)
    expect(mixed[ranges.first]).to eq(old_paragraph.chomp('.'))
  end
end
