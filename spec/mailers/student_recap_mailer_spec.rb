# frozen_string_literal: true

require 'rails_helper'

describe StudentRecapMailer do
  let(:wiki) { Wiki.get_or_create(language: 'en', project: 'wikipedia') }
  let(:course) do
    create(:course, start: 4.months.ago, end: 2.weeks.ago, home_wiki: wiki,
                    slug: 'State_U/Botany_Fall_(2026)', title: 'Botany Fall 2026')
  end
  let(:student) do
    create(:user, username: 'StudentEditor', email: 'student@example.edu', real_name: 'Alex Rivera')
  end
  let(:live_article) do
    create(:article, title: 'Photosynthesis', wiki:, mw_page_id: 25_001, deleted: false)
  end
  let(:deleted_article) do
    create(:article, title: 'Deleted_Entry', wiki:, mw_page_id: 25_002, deleted: true)
  end

  before do
    create(:courses_user, course:, user: student, role: CoursesUsers::Roles::STUDENT_ROLE,
                          character_sum_ms: 2500, references_count: 5, revision_count: 9)
    create(:articles_course, course:, article: live_article, user_ids: [student.id],
                             new_article: true, tracked: true, view_count: 1400)
    create(:articles_course, course:, article: deleted_article, user_ids: [student.id],
                             tracked: true)
  end

  it 'renders the bounded student contribution snapshot and placeholder copy markers' do
    mail = described_class.email(course, student)

    expect(mail.to).to eq(['student@example.edu'])
    expect(mail.subject).to include('[PLACEHOLDER')
    expect(mail.subject).to include('Botany Fall 2026')

    body = mail.body.encoded
    expect(body).to include('Hi Alex Rivera,')
    expect(body).to include('Words added (estimated): 483')
    expect(body).to include('Live mainspace articles edited: 1')
    expect(body).to include('References added: 5')
    expect(body).to include('Revisions recorded: 9')
    expect(body).to include('Photosynthesis')
    expect(body).to include('curid=25001')
    expect(body).to include('course-period article views')
    expect(body).not_to include('Deleted Entry')
    expect(body).to include('[PLACEHOLDER')
  end
end
