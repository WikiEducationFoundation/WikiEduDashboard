# frozen_string_literal: true

require 'base64'
require 'zlib'

# A set of integer ids as one short string, for keeping a long list in a Setting: the
# settings table's value column is TEXT (64 KB), which a YAML list of user ids outgrows at
# about 6,000 of them. Sorted ids are stored as the gaps between them, in base 36, deflated
# and Base64-encoded; all 112,000 students in Wiki Ed courses before December 2022 pack into
# about 47 KB.
module PackedIds
  def self.pack(ids)
    sorted = ids.to_a.sort
    gaps = sorted.each_cons(2).map { |previous, id| id - previous }
    text = [sorted.first, *gaps].compact.map { |n| n.to_s(36) }.join(',')
    Base64.strict_encode64(Zlib::Deflate.deflate(text, Zlib::BEST_COMPRESSION))
  end

  def self.unpack(packed)
    return [] if packed.nil?

    gaps = Zlib::Inflate.inflate(Base64.strict_decode64(packed)).split(',').map { |n| n.to_i(36) }
    total = 0
    gaps.map { |gap| total += gap }
  end
end
