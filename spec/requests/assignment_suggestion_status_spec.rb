# frozen_string_literal: true

require 'rails_helper'
require "#{Rails.root}/lib/wiki_api/article_content"
require "#{Rails.root}/lib/lift_wing_api"

describe 'Assignment suggestion status', type: :request do
  let(:course) { create(:course) }
  let(:student) { create(:user) }
  let(:peer) { create(:user, username: 'Classmate') }
  let(:instructor) { create(:instructor) }
  let(:assignment) { create(:assignment, user: student, course:, role: 0) }
  let(:suggestion) { create(:assignment_suggestion, user: instructor, assignment:) }
  let(:peer_suggestion) { create(:assignment_suggestion, user: peer, assignment:) }
  let(:path) { "/assignments/#{assignment.id}/assignment_suggestions" }

  before do
    create(:courses_user, course:, user: student)
    create(:courses_user, course:, user: peer)
    create(:courses_user, course:, user: instructor, role: CoursesUsers::Roles::INSTRUCTOR_ROLE)
  end

  def sign_in_as(user)
    allow_any_instance_of(ApplicationController).to receive(:current_user).and_return(user)
  end

  def feedback_for(user)
    sign_in_as(user)
    allow_any_instance_of(WikiApi).to receive(:query).and_return(nil)
    get '/revision_feedback.json', params: { title: assignment.article_title,
                                            assignment_id: assignment.id }
    response.parsed_body.fetch('custom').index_by { |item| item['messageId'] }
  end

  it 'shows the status to the assigned student and instructors even without a revision' do
    suggestion
    peer_suggestion
    items = feedback_for(student)
    expect(items[suggestion.id]).to include('addressed' => false, 'canAddress' => true)
    expect(items[peer_suggestion.id]).not_to have_key('addressed')
    expect(feedback_for(instructor)[suggestion.id]).to include('addressed' => false,
                                                               'canAddress' => false)
    expect(feedback_for(peer)[suggestion.id]).not_to have_key('addressed')
    expect(feedback_for(nil)[suggestion.id]).not_to have_key('addressed')
  end

  it 'only marks the selected suggestion and preserves its content on repeated requests' do
    other = create(:assignment_suggestion, user: instructor, assignment:)
    sign_in_as(student)
    2.times do
      patch "#{path}/#{suggestion.id}/address", params: { text: 'changed' }, as: :json
      expect(response).to have_http_status(:no_content)
    end
    expect(suggestion.reload).to be_addressed
    expect(suggestion.text).to eq('Improve this article')
    expect(other.reload).not_to be_addressed
    expect(feedback_for(instructor)[suggestion.id]['addressed']).to be(true)
  end

  it 'shows instructor feedback alongside the article rating' do
    suggestion
    allow_any_instance_of(WikiApi::ArticleContent).to receive(:latest_revision_id).and_return(42)
    allow_any_instance_of(LiftWingApi).to receive(:get_revision_data)
      .with([42]).and_return('42' => { 'prediction' => 'Stub', 'features' => {} })
    expect(feedback_for(student)[suggestion.id]).to include('canAddress' => true)
    expect(response.parsed_body['rating']).to eq('Stub')
  end

  it 'does not allow a reviewer to mark a suggestion as addressed' do
    assignment.update!(role: Assignment::Roles::REVIEWING_ROLE)
    sign_in_as(student)
    patch "#{path}/#{suggestion.id}/address", as: :json
    expect(response).to have_http_status(:unauthorized)
    expect(suggestion.reload).not_to be_addressed
    expect(feedback_for(instructor)[suggestion.id]).not_to have_key('addressed')
  end

  it 'rejects other students, the instructor and signed-out visitors' do
    [peer, instructor, nil].each do |user|
      sign_in_as(user)
      patch "#{path}/#{suggestion.id}/address", as: :json
      expect(response).to have_http_status(:unauthorized)
    end
    expect(suggestion.reload).not_to be_addressed
  end

  it 'lets a second editor read the suggestion but not see or change its status' do
    create(:assignment, course:, user: peer, role: 0, article_id: assignment.article_id,
                        article_title: assignment.article_title)
    suggestion
    note = feedback_for(peer).fetch(suggestion.id)
    expect(note['message']).to eq(suggestion.text)
    expect(note).not_to have_key('addressed')
    expect(note).not_to have_key('canAddress')

    patch "#{path}/#{suggestion.id}/address", as: :json
    expect(response).to have_http_status(:unauthorized)
    expect(suggestion.reload).not_to be_addressed
  end

  it 'does not let the assigned student mark peer feedback' do
    sign_in_as(student)
    patch "#{path}/#{peer_suggestion.id}/address", as: :json
    expect(response).to have_http_status(:unauthorized)
    expect(peer_suggestion.reload).not_to be_addressed
  end

  it 'rejects a suggestion from a different assignment' do
    sign_in_as(student)
    other = create(:assignment, course:, user: peer, role: 0)
    item = create(:assignment_suggestion, user: instructor, assignment: other)
    patch "#{path}/#{item.id}/address", as: :json
    expect(response).to have_http_status(:not_found)
    expect(item.reload).not_to be_addressed
  end

  it 'does not grant access based on assignment ownership after leaving the course' do
    sign_in_as(student)
    suggestion
    student.courses_users.where(course:).delete_all
    patch "#{path}/#{suggestion.id}/address", as: :json
    expect(response).to have_http_status(:unauthorized)
    expect(suggestion.reload).not_to be_addressed
  end
end
