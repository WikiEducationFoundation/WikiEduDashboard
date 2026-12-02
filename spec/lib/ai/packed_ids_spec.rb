# frozen_string_literal: true

require 'rails_helper'
require "#{Rails.root}/lib/ai/packed_ids"

describe PackedIds do
  it 'unpacks to the same ids, sorted' do
    expect(described_class.unpack(described_class.pack(Set[30, 7, 28_574_459, 8])))
      .to eq([7, 8, 30, 28_574_459])
  end

  it 'packs an empty set' do
    expect(described_class.unpack(described_class.pack([]))).to eq([])
  end

  it 'keeps 20,000 user ids well inside a TEXT column' do
    ids = Array.new(20_000) { |i| 1_000_000 + (i * 1_400) + (i % 7) }
    packed = described_class.pack(ids)

    expect(packed.bytesize).to be < 30_000
    expect(described_class.unpack(packed)).to eq(ids)
  end
end
