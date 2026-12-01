# frozen_string_literal: true

require 'rails_helper'
require "#{Rails.root}/lib/course_clone_manager"

describe CourseCloneManager do
  before do
    stub_wiki_validation
    create(:course,
           id: 1,
           school: 'School',
           term: 'Term',
           title: 'Title',
           start: 1.year.ago,
           end: 8.months.ago,
           timeline_start: 11.months.ago,
           timeline_end: 9.months.ago,
           slug: 'School/Title_(Term)',
           passcode: 'code',
           grant_id: '1546-24563',
           flags: { first_flag: 'something', peer_review_count: 3 })
    create(:campaign, id: 1)
    create(:campaigns_course, course_id: 1, campaign_id: 1)
    create(:user, id: 1)
    create(:courses_user,
           user_id: 1,
           course_id: 1,
           role: CoursesUsers::Roles::INSTRUCTOR_ROLE)
    create(:user, id: 2, username: 'user2')
    create(:courses_user,
           user_id: 2,
           course_id: 1,
           role: CoursesUsers::Roles::STUDENT_ROLE)
    create(:week, id: 1, course_id: 1, order: 1)
    create(:block,
           id: 1, week_id: 1, content: 'First Assignment',
           kind: 1, due_date: 10.months.ago, points: 15,
           training_module_ids: [8, 38]) # module 38 triggers replacement
    create(:week, id: 2, course_id: 1, order: 2)
    create(:week, id: 3, course_id: 1, order: 3)
    create(:tag, course_id: 1, key: 'tricky_topic_areas', tag: 'no_medical_topics')
    create(:tag, course_id: 1, key: 'sandboxes', tag: 'no_sandboxes')
    create(:tag, course_id: 1, key: 'working_in_groups', tag: 'working_individually')
    create(:tag, course_id: 1, key: 'index', tag: 'research_write_assignment')
    create(:tag, course_id: 1, key: 'instructor_learner', tag: 'instructor_learner')
    create(:tag, course_id: 1, key: 'topics-biographies', tag: 'biographies')
    # Wizard answers outside the list, which must stay with the original: the
    # research experiment consent, the mentorship request, and a key that only
    # looks like a `topics-` answer.
    create(:tag, course_id: 1, key: 'fall_2026_research_optin', tag: 'fall_2026_research_opted_in')
    create(:tag, course_id: 1, key: 'mentoring', tag: 'mentor_requested')
    create(:tag, course_id: 1, key: 'topicsfoo', tag: 'foo')
    create(:tag, course_id: 1, tag: 'arbitrary_tag')
  end

  let(:clone) { Course.where.not(id: 1).last }
  let(:original) { Course.find(1) }
  let(:instructor) { User.find(1) }

  context 'newly cloned course' do
    before do
      described_class.new(course: Course.find(1), user: User.find(1),
                          clone_assignments: false).clone!
    end

    it 'has creating instructor carried over' do
      expect(clone.instructors.first).to eq(instructor)
    end

    it 'does not carry over students' do
      expect(clone.students).to be_empty
    end

    it 'has a new passcode' do
      expect(clone.passcode).not_to eq(original.passcode)
    end

    it 'does not carry over course dates' do
      expect(clone.start).not_to eq(original.start)
      expect(clone.end).not_to eq(original.end)
      expect(clone.timeline_start).not_to eq(original.timeline_start)
      expect(clone.timeline_end).not_to eq(original.timeline_end)
    end

    it 'does not carry over campaigns (unless open_course_creation is enabled)' do
      expect(clone.campaigns).to be_empty
    end

    it 'has weeks and block content from original' do
      expect(clone.weeks.count).to eq(3)
      expect(clone.weeks.first.order).to eq(1)
      expect(clone.weeks.first.blocks.first.content).to eq('First Assignment')
    end

    it 'unsets block due dates' do
      # Block due dates, which are stored relative to the assignment dates,
      # should be unset.
      expect(clone.weeks.first.blocks.first.due_date).to be_nil
    end

    it 'carries over block points' do
      # Points should carry over.
      expect(clone.weeks.first.blocks.first.points).to eq(15)
    end

    it 'replaces an outdated training module with an updated version' do
      # Module 69 is the updated version of module 35.
      expect(clone.weeks.first.blocks.first.training_module_ids).to eq([8, 72, 73])
    end

    it 'adds tags new/returning and for cloned' do
      tags = clone.tags.pluck(:tag)
      expect(tags).to include('cloned')
      expect(tags).to include('returning_instructor')
    end

    it 'carries over the wizard tags under their keys, but not others' do
      carried = clone.tags.where.not(key: 'course_creator').pluck(:key, :tag)
      expect(carried).to include(%w[tricky_topic_areas no_medical_topics],
                                 %w[sandboxes no_sandboxes],
                                 %w[working_in_groups working_individually],
                                 %w[index research_write_assignment],
                                 %w[instructor_learner instructor_learner],
                                 %w[topics-biographies biographies])
      expect(carried.map(&:last)).not_to include('arbitrary_tag')
      expect(carried.map(&:first))
        .not_to include('fall_2026_research_optin', 'mentoring', 'topicsfoo')
      expect(clone.tags.where(key: 'course_creator').count).to eq(1)
      expect(clone.tags.where(tag: 'cloned').count).to eq(1)
    end

    it 'lets a clone of a research-write course schedule the advice emails' do
      allow(CourseAdviceEmailWorker).to receive(:schedule_email)
      ScheduleCourseAdviceEmails.new(clone).schedule_emails
      expect(CourseAdviceEmailWorker).to have_received(:schedule_email)
        .with(hash_including(course: clone, subject: 'biographies'))
    end

    it 'does not carry over the grant ID' do
      expect(original.grant_id).to eq('1546-24563')
      expect(clone.grant_id).to be_nil
    end

    it 'marks the cloned status as PENDING' do
      expect(clone.cloned_status).to eq(Course::ClonedStatus::PENDING)
    end

    it 'only carries over specific course flags' do
      expect(clone.flags).to eq({ peer_review_count: 3, use_acuwt: true })
    end

    it 'uses the ACUWT update path' do
      expect(clone.use_acuwt?).to eq(true)
    end
  end

  context 'when open course creation is enabled' do
    before do
      allow(Features).to receive(:open_course_creation?).and_return(true)
      described_class.new(course: Course.find(1), user: User.find(1),
                          clone_assignments: false).clone!
    end

    it 'carries over campaigns' do
      expect(clone.campaigns.first.id).to eq(1)
    end
  end

  context 'when a course with the same temporary slug already exists' do
    before do
      described_class.new(course: Course.find(1), user: User.find(1),
                          clone_assignments: false).clone!
    end

    it 'returns the existing clone' do
      existing_clone = Course.last
      reclone = described_class.new(course: Course.find(1), user: User.find(1),
                                    clone_assignments: false).clone!
      expect(reclone).to eq(existing_clone)
    end
  end

  context 'cloned LegacyCourse' do
    before do
      Course.find(1).update(type: 'LegacyCourse')
      described_class.new(course: Course.find(1), user: User.find(1),
                          clone_assignments: false).clone!
    end

    it 'sets the new course type to ClassroomProgramCourse' do
      expect(clone.type).to eq('ClassroomProgramCourse')
    end
  end

  context 'with a preset campaign' do
    let(:slug) { 'new_campaign_slug' }
    let!(:new_campaign) { create(:campaign, id: 2, title: 'New Campaign', slug:) }

    def clone_into_campaign
      described_class.new(course: Course.find(1), user: User.find(1),
                          clone_assignments: false, campaign_slug: slug).clone!
    end

    it 'allows for the campaign to be set where course creation is open' do
      allow(Features).to receive(:open_course_creation?).and_return(true)
      campaign_clone = clone_into_campaign

      expect(campaign_clone.campaigns.length).to eq(1)
      expect(campaign_clone.campaigns).to include(new_campaign)
    end

    it 'allows an admin to set the campaign on Wiki Ed' do
      User.find(1).update(permissions: User::Permissions::ADMIN)
      expect(clone_into_campaign.campaigns).to include(new_campaign)
    end

    # On Wiki Ed, adding a course to a campaign approves it.
    it 'ignores the campaign for a non-admin on Wiki Ed' do
      expect(clone_into_campaign.campaigns).to be_empty
    end
  end

  context 'with multiple tracked wikis' do
    let(:wikidata) { Wiki.get_or_create(language: nil, project: 'wikidata') }

    before do
      stub_wiki_validation
      course = Course.find(1)
      course.wikis.push wikidata

      described_class.new(course: Course.find(1), user: User.find(1),
                          clone_assignments: false).clone!
    end

    it 'carries wikis over to clone' do
      expect(clone.wikis.include?(wikidata)).to be true
    end
  end
  context 'when clone_assignments is true' do
    before do
      create(:assignment, course_id: 1, user_id: nil, role: 0, wiki_id: 1,
                          article_title: 'Available_one', flags: { available_article: true })
      create(:assignment, course_id: 1, user_id: 2, role: 0, wiki_id: 1,
                          article_title: 'Claimed_one')
      described_class.new(course: Course.find(1), user: User.find(1),
                          clone_assignments: true).clone!
    end

    it 'copies the available articles as available articles' do
      copied = clone.assignments.find_by(article_title: 'Available_one')
      expect(copied.user_id).to be_nil
      expect(copied.flags[:available_article]).to be(true)
    end

    it 'does not copy articles assigned to students' do
      expect(clone.assignments.where(article_title: 'Claimed_one')).to be_empty
    end
  end

  context 'when the source course is in privacy mode' do
    let(:source) { Course.find(1) }
    let(:clone) do
      described_class.new(course: source, user: User.find(1), clone_assignments: false).clone!
    end

    before do
      # What a privacy-mode course actually stores: the stand-ins, not the real values.
      source.update!(title: obfuscated_title(7), school: obfuscated_school,
                     slug: obfuscated_slug('Term', sequence: 7))
      create(:confidential_course_detail, course: source, sequence: 7,
                                          real_title: 'Introduction to Biology',
                                          real_school: 'State University')
    end

    it 'gives the clone its own privacy-mode sequence' do
      expect(clone.confidential_course_detail.sequence).not_to eq(7)
    end

    it 'carries the real values over to the clone' do
      expect(clone.confidential_course_detail.real_title).to eq('Introduction to Biology')
      expect(clone.confidential_course_detail.real_school).to eq('State University')
    end

    it 'gives the clone a slug that is neither the source slug nor identifying' do
      expect(clone.slug).not_to eq(source.slug)
      expect(clone.slug).not_to include('Biology')
      expect(clone.slug).not_to include('State')
    end

    it 'leaves the clone in privacy mode' do
      expect(clone).to be_confidential
    end

    # An ordinary re-clone collides on the clone's slug and gets the pending
    # clone back. A privacy-mode clone has a fresh number, so nothing collides.
    it 'returns the pending clone when the course is cloned again' do
      again = described_class.new(course: source, user: User.find(1),
                                  clone_assignments: false).clone!
      expect(again.id).to eq(clone.id)
      expect(Course.where.not(id: 1).count).to eq(1)
    end

    it 'does not persist a clone without its detail record' do
      allow(ConfidentialCourseDetail).to receive(:create!)
        .and_raise(ActiveRecord::RecordInvalid)
      expect { clone }.to raise_error(ActiveRecord::RecordInvalid)
      expect(Course.where.not(id: 1)).to be_empty
    end

    it 'retries with a fresh sequence when another course takes the one it picked' do
      # Another privacy-mode course already holds sequence 8, so the first
      # attempt collides on the unique index and the second gets 9.
      other = create(:course, title: 'Other', school: 'Elsewhere', slug: 'Elsewhere/Other')
      create(:confidential_course_detail, course: other, sequence: 8)
      allow(ConfidentialCourseDetail).to receive(:next_sequence).and_return(8, 9)
      expect(clone.confidential_course_detail.sequence).to eq(9)
      expect(Course.where.not(id: [1, other.id]).count).to eq(1)
    end
  end
end
