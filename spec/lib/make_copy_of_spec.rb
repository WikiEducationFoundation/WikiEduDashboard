# frozen_string_literal: true

require 'rails_helper'
require "#{Rails.root}/setup/populate_dashboard"

describe 'make_copy_of' do
let(:url) { 'https://example.org/courses/School/Course' }
let(:course) do
    { slug: 'School/Course', title: 'Course', school: 'School', term: 'Term',
start: '2020-01-01', end: '2020-02-01', type: 'BasicCourse',
home_wiki: { language: 'en', project: 'wikipedia' }, wikis: [] }
end

it 'saves no course if a download fails' do
    stub_request(:get, "#{url}/course.json").to_return(body: { course: }.to_json)
    stub_request(:get, "#{url}/users.json").to_timeout

    expect { make_copy_of(url) }.to raise_error(Net::OpenTimeout)
    expect(Course.count).to eq(0)
end
end