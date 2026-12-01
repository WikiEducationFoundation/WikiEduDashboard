# frozen_string_literal: true

require 'rails_helper'
require "#{Rails.root}/lib/ai/prose_sentences"

describe ProseSentences do
  it 'counts the sentences of each paragraph' do
    text = "The strike began in February 1903. It ended in March.\n\n" \
           'Growers recognized the union for a short time.'
    expect(described_class.new(text).count).to eq(3)
  end

  it 'joins a split after an abbreviation' do
    text = 'The Piano Trio No. 2 in C major was written in 1880 and 1882.'
    expect(described_class.new(text).sentences).to eq([text])
  end

  it 'leaves out headings, fragments and citation lines' do
    text = "Reception\n" \
           "Critics praised the trio's slow movement at its premiere.\n" \
           "[citation needed]\n" \
           "StripAIDS USA (1988)\n" \
           "Philosophy and Literature 25.1 (2001): 31-45.\n" \
           "Field Guide to Alaska Wildflowers (1989)\n" \
           '| alma_mater = University of California, Irvine (BA) Brown University (PhD)'
    expect(described_class.new(text).sentences)
      .to eq(["Critics praised the trio's slow movement at its premiere."])
  end

  it 'keeps sentences apart after a year, an abbreviation, or a very short one' do
    expect(described_class.new('The war ended in 1918. 1919 brought renewed fighting.').count)
      .to eq(2)
    expect(described_class.new('He left the U.S. They later returned home.').count).to eq(2)
    expect(described_class.new('The ship sank. All died.').count).to eq(2)
  end

  it 'counts a sentence that ends with a year in parentheses' do
    expect(described_class.new('She published The Book (1999).').count).to eq(1)
  end
end
