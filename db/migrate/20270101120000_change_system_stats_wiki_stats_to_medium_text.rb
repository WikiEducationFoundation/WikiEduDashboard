# frozen_string_literal: true

# wiki_stats has an entry for every wiki that a course tracks, not only home
# wikis, so a 64 KB text column fills up at around 400 wikis. Saving then fails
# and that day's whole snapshot is lost.
class ChangeSystemStatsWikiStatsToMediumText < ActiveRecord::Migration[8.1]
  def up
    change_column :system_stats, :wiki_stats, :text, size: :medium
  end

  def down
    change_column :system_stats, :wiki_stats, :text
  end
end
