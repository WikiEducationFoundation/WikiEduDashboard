# frozen_string_literal: true

require 'rails_helper'

describe 'Process health page', type: :request do
  let(:admin) { create(:admin) }

  before do
    allow(Features).to receive(:wiki_ed?).and_return(true)
    ProcessHealthCheck.create!(key: 'PlagiabotImporter', last_outcome: 'failed',
                               failing_since: Time.utc(2026, 12, 1, 9, 30),
                               consecutive_failures: 4, last_error: 'Faraday::TimeoutError: slow')
  end

  it 'shows admins each failing process, since when, and its error' do
    login_as admin
    get '/admin/health'
    row = Capybara.string(response.body).find('tr', text: 'PlagiabotImporter')
    expect(row).to have_text('Failing')
    expect(row).to have_text('2026-12-01 09:30 UTC')
    expect(row).to have_text('Faraday::TimeoutError: slow')
  end

  it 'counts the problems on the admin page' do
    login_as admin
    get '/admin'
    link = Capybara.string(response.body).find_link(href: '/admin/health')
    expect(link.text.squish).to end_with(': 1')
  end

  it 'is not available to other users' do
    login_as create(:user)
    get '/admin/health'
    expect(response).to have_http_status(:unauthorized)
  end
end
