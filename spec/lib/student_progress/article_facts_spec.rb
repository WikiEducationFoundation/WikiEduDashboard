# frozen_string_literal: true

require 'rails_helper'
require "#{Rails.root}/lib/student_progress/article_facts"

describe StudentProgress::ArticleFacts do
  let(:course) { create(:course) }
  let(:student) { create(:user, username: 'writer') }
  let(:wiki) { course.home_wiki }

  def assign(user: student, title: 'Chromatic aberration',
             role: Assignment::Roles::ASSIGNED_ROLE, article: nil)
    Assignment.create!(course:, user:, wiki:, role:, article_title: title, article:)
  end

  # The statuses live in assignment.flags under the pipeline's own key, which is
  # what CheckAssignmentStatus writes and AssignmentPipeline reads back.
  def mark_created(assignment, page)
    assignment.update_sandbox_status(page, AssignmentPipeline::SandboxStatuses::EXISTS_IN_USERSPACE)
  end

  def work_for(user = student)
    roster = StudentProgress::Roster.new(course:, user_ids: [user.id])
    described_class.new(roster).articles_for(user)
  end

  it 'lists the assigned article with a link to the live page' do
    assign
    article = work_for.first
    expect(article.title).to eq('Chromatic aberration')
    expect(article.url).to include('Chromatic_aberration')
  end

  # A reviewing assignment is the peer-review stage, reported by its own column.
  it 'ignores reviewing assignments' do
    assign(title: 'Mine', role: Assignment::Roles::ASSIGNED_ROLE)
    assign(title: 'Someone elses', role: Assignment::Roles::REVIEWING_ROLE)
    expect(work_for.map(&:title)).to eq(['Mine'])
  end

  describe 'the pages of the writing process' do
    it 'points at the bibliography, outline and draft, in that order' do
      assignment = assign
      pages = work_for.first.pages

      expect(pages.map(&:kind)).to eq(%i[bibliography outline draft])
      expect(pages.first.url).to eq("#{wiki.base_url}/wiki/#{assignment.bibliography_pagename}")
      expect(pages.second.url).to eq("#{wiki.base_url}/wiki/#{assignment.outline_pagename}")
      expect(pages.third.url).to eq(assignment.sandbox_url)
    end

    it 'reports nothing as created until the status says so' do
      assign
      expect(work_for.first.pages.map(&:created)).to all(be(false))
    end

    it 'reports a page as created once its status is set' do
      assignment = assign
      mark_created(assignment, :bibliography)

      pages = work_for.first.pages.index_by(&:kind)
      expect(pages[:bibliography].created).to be(true)
      expect(pages[:outline].created).to be(false)
    end

    # Any of the exists-* statuses means the student has started it; only
    # DOES_NOT_EXIST means they haven't.
    it 'counts a page moved to mainspace as created' do
      assignment = assign
      assignment.update_sandbox_status(:outline,
                                       AssignmentPipeline::SandboxStatuses::EXISTS_IN_MAINSPACE)
      expect(work_for.first.pages.find { |p| p.kind == :outline }.created).to be(true)
    end

    # Nothing drafts in a sandbox on these courses, so there is no draft to
    # point at.
    it 'leaves out the draft sandbox when the course edits live articles' do
      course.flags[:no_sandboxes] = true
      course.save!
      assign

      expect(work_for.first.pages.map(&:kind)).to eq(%i[bibliography outline])
    end
  end

  describe 'the live article' do
    it 'is not live until the article exists on the wiki' do
      assign
      expect(work_for.first.live).to be(false)
      expect(work_for.first.stats.characters).to eq(0)
    end

    it 'identifies the live article for the article viewer once it exists' do
      assignment = assign
      expect(work_for.first.article_id).to be_nil

      article = create(:article, title: 'Chromatic_aberration', wiki:, mw_page_id: 4242)
      assignment.update!(article:)
      live = work_for.first
      expect([live.article_id, live.mw_page_id]).to eq([article.id, 4242])
      expect([live.language, live.project]).to eq([wiki.language, wiki.project])
    end

    it 'sums only the timeslices this student contributed to' do
      article = create(:article, title: 'Chromatic_aberration', wiki:)
      other = create(:user, username: 'classmate')
      assign(article:)
      ArticleCourseTimeslice.create!(course:, article:, character_sum: 400,
                                     references_count: 3, revision_count: 2,
                                     user_ids: [student.id],
                                     start: 2.days.ago, end: 1.day.ago)
      ArticleCourseTimeslice.create!(course:, article:, character_sum: 900,
                                     references_count: 9, revision_count: 5,
                                     user_ids: [other.id],
                                     start: 1.day.ago, end: Time.zone.now)

      stats = work_for.first.stats
      expect(work_for.first.live).to be(true)
      expect(stats.characters).to eq(400)
      expect(stats.references).to eq(3)
      expect(stats.revisions).to eq(2)
    end

    it 'adds up a student’s work across timeslices' do
      article = create(:article, title: 'Chromatic_aberration', wiki:)
      assign(article:)
      2.times do |i|
        ArticleCourseTimeslice.create!(course:, article:, character_sum: 150,
                                       references_count: 1, revision_count: 1,
                                       user_ids: [student.id],
                                       start: (i + 2).days.ago, end: (i + 1).days.ago)
      end

      expect(work_for.first.stats.characters).to eq(300)
      expect(work_for.first.stats.revisions).to eq(2)
    end

    context 'when the course uses ACUWT' do
      let(:course) { create(:course, flags: { use_acuwt: true }) }

      it 'counts only this student\'s edits in a timeslice shared with a classmate' do
        article = create(:article, title: 'Chromatic_aberration', wiki:)
        other = create(:user, username: 'classmate')
        assign(article:)
        [[student, 400, 3, 2], [other, 900, 9, 5]].each do |user, chars, refs, revs|
          create(:article_course_user_wiki_timeslice, course:, article:, user:, wiki:,
                 character_sum: chars, references_count: refs, revision_count: revs,
                 start: 2.days.ago, end: 1.day.ago)
        end

        stats = work_for.first.stats
        expect(stats.characters).to eq(400)
        expect(stats.references).to eq(3)
        expect(stats.revisions).to eq(2)
      end
    end
  end

  # The roster path: one instance covers every student, so the drill-down doesn't
  # run four queries per row.
  it 'indexes a whole roster by user' do
    classmate = create(:user, username: 'classmate')
    assign(title: 'Mine')
    assign(user: classmate, title: 'Theirs')

    work = described_class.new(StudentProgress::Roster.new(course:,
                                                        user_ids: [student.id, classmate.id]))
    expect(work.articles_for(student).map(&:title)).to eq(['Mine'])
    expect(work.articles_for(classmate).map(&:title)).to eq(['Theirs'])
  end

  it 'gives each of a student\'s articles its own entry' do
    first = assign(title: 'First')
    second = assign(title: 'Second')
    second.update_status(AssignmentPipeline::AssignmentStatuses::BIBLIOGRAPHY_COMPLETE)

    articles = work_for
    expect(articles.map(&:assignment_id)).to eq([first.id, second.id])
    expect(articles.map(&:status))
      .to eq([AssignmentPipeline::AssignmentStatuses::NOT_YET_STARTED,
              AssignmentPipeline::AssignmentStatuses::BIBLIOGRAPHY_COMPLETE])
  end

  it 'reports when the current status was set, and nil before any was' do
    assignment = assign
    expect(work_for.first.status_updated_at).to be_nil

    assignment.update_status(AssignmentPipeline::AssignmentStatuses::BIBLIOGRAPHY_COMPLETE)
    expect(work_for.first.status_updated_at).to be_within(1.minute).of(Time.zone.now)
  end

  it 'lists the pipeline the course\'s sandbox mode uses' do
    assign
    expect(work_for.first.statuses).to eq(AssignmentPipeline::PIPELINES[:assignment])
  end

  describe 'assigned_at' do
    it 'is when the assignment was created for the student' do
      assignment = assign
      expect(work_for.first.assigned_at).to eq(assignment.created_at)
    end

    it 'is left out for a claimed Available Article, whose record predates the claim' do
      assign.update!(flags: { available_article: true })
      expect(work_for.first.assigned_at).to be_nil
    end

    it 'is left out for records from before claims were flagged' do
      assign.update_column(:created_at, Time.zone.parse('2024-09-01'))
      expect(work_for.first.assigned_at).to be_nil
    end
  end

  it 'is empty for a student with no assignment, and for no user at all' do
    work = described_class.new(StudentProgress::Roster.new(course:, user_ids: [student.id]))
    expect(work.articles_for(student)).to be_empty
    expect(work.articles_for(nil)).to be_empty
  end
end
