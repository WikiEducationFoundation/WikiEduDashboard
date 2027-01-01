# frozen_string_literal: true

require 'rails_helper'

describe ReassignSandbox do
  let(:course) { create(:course) }
  let(:wiki) { course.home_wiki }
  let(:api) { instance_double(WikiApi) }
  let(:original) { create(:user, username: 'Original') }
  let(:editor) { create(:user, username: 'NextEditor') }
  let(:reviewer) { create(:user, username: 'Peer') }
  let(:first) { assign_article(original) }
  let(:review) { assign_article(reviewer, role: 1) }
  let(:new_editor) { assign_article(editor) }

  def assign_article(user, **options)
    create(:assignment, course:, wiki:, user:, role: 0, **options)
  end

  def missing_pages(titles)
    pages = titles.each_with_index.to_h do |title, index|
      [(-index - 1).to_s, { 'title' => title.tr('_', ' '), 'missing' => '' }]
    end
    { 'pages' => pages }
  end

  before do
    stub_wiki_validation
    allow(WikiApi).to receive(:new).with(wiki).and_return(api)
    allow(api).to receive(:get_page_info) { |titles| missing_pages(titles) }
  end

  it 'links an earlier peer review to the first editor' do
    review
    expect(new_editor.sandbox_url).to eq(new_editor.default_sandbox_url)
    expect(review.reload.sandbox_url).to eq(new_editor.sandbox_url)
  end

  it 'keeps the group together when the original editor leaves before drafting' do
    first
    new_editor
    review
    first.destroy!
    expect(new_editor.reload.sandbox_url).to eq(new_editor.default_sandbox_url)
    expect(review.reload.sandbox_url).to eq(new_editor.sandbox_url)
  end

  def stub_existing_draft
    allow(api).to receive(:get_page_info) do |titles|
      info = missing_pages(titles)
      info['pages'].values.first.delete('missing')
      info
    end
  end

  it 'keeps the previous draft if the last editor leaves and another joins later' do
    first
    review
    stub_existing_draft
    first.destroy!
    expect(new_editor.sandbox_url).to eq(first.sandbox_url)
    expect(review.reload.sandbox_url).to eq(first.sandbox_url)
  end

  it 'keeps an existing draft after both the owner and a co-editor leave' do
    first
    new_editor
    review
    stub_existing_draft
    first.destroy!
    later_review = assign_article(create(:user, username: 'SecondPeer'), role: 1)
    new_editor.reload.destroy!
    replacement = assign_article(create(:user, username: 'Replacement'))
    expect(replacement.sandbox_url).to eq(first.sandbox_url)
    expect(later_review.reload.sandbox_url).to eq(first.sandbox_url)
    expect(review.reload.sandbox_url).to eq(first.sandbox_url)
  end

  it 'checks the draft, bibliography, outline and peer review before switching' do
    first
    new_editor
    review
    pages = [first.sandbox_pagename, first.bibliography_pagename, first.outline_pagename,
             review.peer_review_pagename]
    expect(api).to receive(:get_page_info).with(match_array(pages)) do
      info = missing_pages(pages)
      info['pages'].values.last.delete('missing')
      info
    end
    first.destroy!
    expect(new_editor.reload.sandbox_url).to eq(first.sandbox_url)
    expect(review.reload.sandbox_url).to eq(first.sandbox_url)
  end

  it 'preserves the shared link if the wiki is unavailable' do
    first
    new_editor
    allow(api).to receive(:get_page_info).and_return(nil)
    first.destroy!
    expect(new_editor.reload.sandbox_url).to eq(first.sandbox_url)
  end

  it 'leaves a custom review link alone' do
    first
    review.update_sandbox_url(review.default_sandbox_url('Custom'))
    first.destroy!
    expect(new_editor.sandbox_url).to eq(new_editor.default_sandbox_url)
    expect(review.reload.sandbox_url).to eq(review.default_sandbox_url('Custom'))
  end

  it 'does not change a shared draft when a non-owner leaves' do
    first
    new_editor
    review
    expect(api).not_to receive(:get_page_info)
    new_editor.destroy!
    expect(review.reload.sandbox_url).to eq(first.sandbox_url)
  end

  it 'leaves unrelated courses, wikis and case-sensitive titles alone' do
    first
    french = Wiki.find_or_create_by!(language: 'fr', project: 'wikipedia')
    elsewhere = [
      assign_article(reviewer, course: create(:course, slug: 'Other/Course'), role: 1),
      assign_article(reviewer, wiki: french, role: 1),
      assign_article(reviewer, article_title: 'SIDEROCALIN', role: 1)
    ]
    expect(api).not_to receive(:get_page_info)
    first.destroy!
    elsewhere.each { |row| expect(row.reload.sandbox_url).to eq(row.default_sandbox_url) }
  end

  it 'preserves a review link if the wiki omits a page from the response' do
    review
    allow(api).to receive(:get_page_info) { |titles| missing_pages(titles.drop(1)) }
    new_editor
    expect(review.reload.sandbox_url).to eq(review.default_sandbox_url)
  end

  it 'recognizes localized titles returned by MediaWiki' do
    review
    allow(api).to receive(:get_page_info) do |titles|
      localized = titles.map { |title| title.sub('User:', 'Utilisateur:') }
      mappings = titles.zip(localized).map { |from, to| { 'from' => from, 'to' => to } }
      missing_pages(localized).merge('normalized' => mappings)
    end
    new_editor
    expect(review.reload.sandbox_url).to eq(new_editor.sandbox_url)
  end

  it 'rejects a missing result for the wrong page' do
    review
    allow(api).to receive(:get_page_info) do |titles|
      missing_pages(['User:Unrelated/Draft', *titles.drop(1)])
    end
    new_editor
    expect(review.reload.sandbox_url).to eq(review.default_sandbox_url)
  end

  it 'preserves a custom link chosen while waiting for a new editor' do
    first
    review
    first.destroy!
    custom_url = review.default_sandbox_url('Custom')
    review.reload.update_sandbox_url(custom_url)
    expect(api).not_to receive(:get_page_info)
    expect(new_editor.sandbox_url).to eq(new_editor.default_sandbox_url)
    expect(review.reload.sandbox_url).to eq(custom_url)
  end

  it 'does not overwrite a manual edit during a wiki check' do
    review
    custom_url = review.default_sandbox_url('Custom')
    allow(api).to receive(:get_page_info) do |titles|
      review.update_sandbox_url(custom_url)
      missing_pages(titles)
    end
    new_editor
    expect(review.reload.sandbox_url).to eq(custom_url)
  end
end
