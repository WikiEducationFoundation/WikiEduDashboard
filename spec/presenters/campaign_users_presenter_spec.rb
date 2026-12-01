# frozen_string_literal: true

require 'rails_helper'
require_relative '../../app/presenters/campaign_users_presenter'

describe CampaignUsersPresenter do
  let(:campaign) { create(:campaign) }
  let!(:course1) do
    create(:course, title: 'Biology 101', slug: 'State/Biology_101_(Fall_2024)')
  end
  let!(:course2) do
    create(:course, title: 'History of Art', slug: 'Arts/History_of_Art_(Fall_2024)')
  end
  let!(:user1) { create(:user, username: 'AliceEditor') }
  let!(:user2) { create(:user, username: 'BobWriter') }
  let!(:user3) { create(:user, username: 'CharlieWiki') }

  let!(:cu1) do
    create(:courses_user, course: course1, user: user1,
                          role: CoursesUsers::Roles::STUDENT_ROLE, revision_count: 50)
  end
  let!(:cu2) do
    create(:courses_user, course: course2, user: user2,
                          role: CoursesUsers::Roles::STUDENT_ROLE, revision_count: 20)
  end
  let!(:cu3) do
    create(:courses_user, course: course1, user: user3,
                          role: CoursesUsers::Roles::STUDENT_ROLE, revision_count: 5)
  end

  let(:courses) { campaign.nonprivate_courses }
  let(:courses_users) do
    CoursesUsers.where(course: courses, role: CoursesUsers::Roles::STUDENT_ROLE)
                .eager_load(:user, :course)
  end
  let(:page) { 1 }
  let(:sort_column) { 'revision_count' }
  let(:sort_direction) { 'DESC' }

  subject(:presenter) do
    described_class.new(
      courses_users:,
      courses:,
      page:,
      sort_column:,
      sort_direction:
    )
  end

  before do
    create(:campaigns_course, campaign:, course: course1)
    create(:campaigns_course, campaign:, course: course2)
  end

  describe '#program_options' do
    it 'returns campaign courses ordered by title as [title, id] pairs' do
      expect(presenter.program_options).to eq([
        ['Biology 101', course1.id],
        ['History of Art', course2.id]
      ])
    end
  end

  describe '#build_search_terms' do
    it 'returns empty string when no filters are provided' do
      expect(presenter.build_search_terms({})).to eq('')
    end

    it 'includes username_query when present' do
      expect(presenter.build_search_terms(username_query: 'Alice')).to eq('username: Alice')
    end

    it 'includes edit count range when min and max are present' do
      terms = presenter.build_search_terms(edit_count_min: '10', edit_count_max: '60')
      expect(terms).to eq('edit_count: 10 - 60')
    end

    it 'includes program titles for selected program ids' do
      terms = presenter.build_search_terms(program: [course1.id.to_s, course2.id.to_s])
      expect(terms).to eq('program: Biology 101, History of Art')
    end
  end

  describe '#filter_users' do
    it 'returns all students ordered by revision_count DESC by default' do
      expect(presenter.filter_users({}).to_a).to eq([cu1, cu2, cu3])
    end

    it 'filters by username case-insensitively' do
      expect(presenter.filter_users(username_query: 'alice').to_a).to eq([cu1])
    end

    it 'filters by edit_count_min only' do
      expect(presenter.filter_users(edit_count_min: '20').to_a).to eq([cu1, cu2])
    end

    it 'filters by edit_count_max only' do
      expect(presenter.filter_users(edit_count_max: '20').to_a).to eq([cu2, cu3])
    end

    it 'filters by edit_count_min and edit_count_max together' do
      expect(presenter.filter_users(edit_count_min: '10', edit_count_max: '30').to_a).to eq([cu2])
    end

    it 'filters by a single program' do
      expect(presenter.filter_users(program: [course2.id.to_s]).to_a).to eq([cu2])
    end

    it 'filters by multiple programs' do
      results = presenter.filter_users(program: [course1.id.to_s, course2.id.to_s]).to_a
      expect(results).to eq([cu1, cu2, cu3])
    end

    it 'combines username, edit count, and program filters' do
      results = presenter.filter_users(
        username_query: 'a',
        edit_count_min: '10',
        program: [course1.id.to_s]
      ).to_a
      expect(results).to eq([cu1])
    end

    it 'handles invalid integer values gracefully' do
      results = presenter.filter_users(edit_count_min: 'invalid').to_a
      expect(results).to eq([cu1, cu2, cu3])
    end

    it 'paginates 25 items per page' do
      25.times do |i|
        u = create(:user, username: "PagedUser#{i}")
        create(:courses_user, course: course1, user: u,
                              role: CoursesUsers::Roles::STUDENT_ROLE, revision_count: 1)
      end

      page1 = presenter.filter_users({})
      expect(page1.length).to eq(25)
      expect(page1.total_entries).to eq(28)
      expect(page1.total_pages).to eq(2)

      page2_presenter = described_class.new(
        courses_users:, courses:, page: 2, sort_column:, sort_direction:
      )
      expect(page2_presenter.filter_users({}).length).to eq(3)
    end

    context 'when sorting by username ASC' do
      let(:sort_column) { 'username' }
      let(:sort_direction) { 'ASC' }

      it 'orders by username ascending' do
        expect(presenter.filter_users({}).to_a).to eq([cu1, cu2, cu3])
      end
    end

    context 'when sorting by course_title DESC' do
      let(:sort_column) { 'course_title' }
      let(:sort_direction) { 'DESC' }

      it 'orders by course title descending with username tie-breaker' do
        expect(presenter.filter_users({}).to_a).to eq([cu2, cu1, cu3])
      end
    end
  end
end
