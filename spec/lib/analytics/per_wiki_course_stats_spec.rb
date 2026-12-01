# frozen_string_literal: true

require 'rails_helper'
require "#{Rails.root}/lib/analytics/per_wiki_course_stats"

describe PerWikiCourseStats do
  let(:wiki) { Wiki.get_or_create(language: 'en', project: 'wikipedia') }
  let(:course) { create(:course, home_wiki: wiki) }
  let(:stats) { described_class.new(course).wiki_stats(wiki) }

  before do
    tracked = create(:article, wiki:, title: 'Tracked')
    untracked = create(:article, wiki:, title: 'Untracked')
    deleted = create(:article, wiki:, title: 'Deleted', deleted: true)
    create(:articles_course, course:, article: tracked)
    create(:articles_course, course:, article: untracked, tracked: false)
    create(:articles_course, course:, article: deleted)
  end

  it 'counts only tracked articles that still exist as articles edited' do
    expect(stats["#{wiki.domain}_articles_edited"]).to eq(1)
  end
end
