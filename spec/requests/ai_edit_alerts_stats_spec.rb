# frozen_string_literal: true

require 'rails_helper'

describe 'AI edit alert statistics', type: :request do
  let(:course) { create(:course) }
  let(:article) { create(:article) }
  let(:student) { create(:user) }

  before do
    login_as create(:admin)
    allow(AiEditAlertMailer).to receive(:send_emails)
  end

  def generate_alert(revision_id)
    AiEditAlert.generate_alert_from_pangram(
      course_id: course.id, article_id: article.id, user_id: student.id,
      article_title: article.title, revision_id:, pangram_details: {}
    )
  end

  it 'counts a repeat page only after two ordinary alerts' do
    PreexistingAiTextAlert.create!(course:, article:, user: student, revision_id: 121)
    generate_alert(122)
    get '/ai_edit_alerts_stats/all_campaigns.json'
    expect(response.parsed_body).to include('total_alerts' => 1, 'pages_with_multiple_alerts' => 0)

    generate_alert(123)
    get '/ai_edit_alerts_stats/all_campaigns.json'
    expect(response.parsed_body).to include('total_alerts' => 2, 'pages_with_multiple_alerts' => 1)
  end
end
