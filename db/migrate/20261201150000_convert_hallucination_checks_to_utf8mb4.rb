# frozen_string_literal: true

# CreateHallucinationChecks did not pin a charset, so on production the table
# took the database's 3-byte utf8 default, and the first check failed to save
# a GPTZero result containing an emoji. As with ConvertAiDetectionSamplesToUtf8mb4,
# the table must be utf8mb4 like every other table in schema.rb. It has no
# indexes on text columns, so the ROW_FORMAT change that migration needed
# isn't needed here.
class ConvertHallucinationChecksToUtf8mb4 < ActiveRecord::Migration[8.1]
  def up
    execute 'ALTER TABLE hallucination_checks ' \
            'CONVERT TO CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci'
  end

  def down
    # Nothing to undo: a utf8mb4 table holds everything the utf8 table held.
  end
end
