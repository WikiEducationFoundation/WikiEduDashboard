# frozen_string_literal: true

require 'rails_helper'

describe SystemStatUpdateWorker do
  let(:wiki) { Wiki.default_wiki }

  # Create a currently running, non-private course with stats
  let!(:active_course) do
    create(:course,
           start: 1.month.ago,
           end: 1.month.from_now,
           slug: 'School/Active_(term)',
           revision_count: 500,
           view_sum: 10_000,
           article_count: 50,
           new_article_count: 10,
           character_sum: 100_000,
           home_wiki_id: wiki.id,
           private: false)
  end

  # Create an archived course
  let!(:archived_course) do
    create(:course,
           start: 2.years.ago,
           end: 1.year.ago,
           slug: 'School/Archived_(term)',
           revision_count: 300,
           view_sum: 5_000,
           article_count: 30,
           new_article_count: 5,
           character_sum: 50_000,
           home_wiki_id: wiki.id,
           private: false)
  end

  # Private course — should be excluded from all counts
  let!(:private_course) do
    create(:course,
           start: 1.month.ago,
           end: 1.month.from_now,
           slug: 'School/Private_(term)',
           revision_count: 999,
           view_sum: 999,
           home_wiki_id: wiki.id,
           private: true)
  end

  # Create an instructor for the active course
  let!(:instructor) do
    user = create(:user, username: 'Instructor1')
    create(:courses_user, course: active_course, user: user,
                          role: CoursesUsers::Roles::INSTRUCTOR_ROLE)
    user
  end

  # Create a student who registered during the course (new editor)
  let!(:new_editor) do
    user = create(:user, username: 'NewEditor1',
                         registered_at: active_course.start + 1.week)
    create(:courses_user, course: active_course, user: user,
                          role: CoursesUsers::Roles::STUDENT_ROLE)
    user
  end

  # Create a student who registered 30 days before course start
  # (within 60-day pre-window, but NOT during the course itself)
  let!(:preregistered_editor) do
    user = create(:user, username: 'PreregEditor1',
                         registered_at: active_course.start - 30.days)
    create(:courses_user, course: active_course, user: user,
                          role: CoursesUsers::Roles::STUDENT_ROLE)
    user
  end

  # Create a student who registered before the 60-day window (NOT a new editor)
  let!(:existing_editor) do
    user = create(:user, username: 'ExistingEditor1',
                         registered_at: active_course.start - 1.year)
    create(:courses_user, course: active_course, user: user,
                          role: CoursesUsers::Roles::STUDENT_ROLE)
    user
  end

  describe '#perform' do
    before do
      allow(Features).to receive(:wiki_ed?).and_return(false)
    end

    it 'runs on Wiki Ed dashboard' do
      allow(Features).to receive(:wiki_ed?).and_return(true)
      expect { described_class.new.perform }.to change(SystemStat, :count).by(1)
    end

    it 'creates a system stat record for today' do
      expect { described_class.new.perform }.to change(SystemStat, :count).by(1)
      stat = SystemStat.find_by(snapshot_date: Time.zone.today)
      expect(stat).to be_present
    end

    it 'computes correct aggregate totals (excludes private courses)' do
      described_class.new.perform
      stat = SystemStat.find_by(snapshot_date: Time.zone.today)

      # Only active_course + archived_course (private excluded)
      expect(stat.total_edits).to eq(800)          # 500 + 300
      expect(stat.total_article_views).to eq(15_000) # 10000 + 5000
      expect(stat.total_articles_improved).to eq(80)  # 50 + 30
      expect(stat.total_articles_created).to eq(15)   # 10 + 5
      expect(stat.total_characters_added).to eq(150_000) # 100000 + 50000
    end

    it 'computes active and archived program counts' do
      described_class.new.perform
      stat = SystemStat.find_by(snapshot_date: Time.zone.today)

      expect(stat.active_programs_count).to eq(1)   # only active_course
      expect(stat.archived_programs_count).to eq(1)  # only archived_course
    end

    it 'counts new editors (original: registered during course)' do
      described_class.new.perform
      stat = SystemStat.find_by(snapshot_date: Time.zone.today)

      # new_editor registered during course → counted
      # preregistered_editor registered 30 days before start → NOT counted (outside course window)
      # existing_editor registered 1 year before → NOT counted
      expect(stat.new_editors_count).to eq(1)
    end

    it 'counts new editors with preregistration (60-day window)' do
      described_class.new.perform
      stat = SystemStat.find_by(snapshot_date: Time.zone.today)

      # new_editor registered during course → counted
      # preregistered_editor registered 30 days before start → counted (within 60-day window)
      # existing_editor registered 1 year before → NOT counted
      expect(stat.new_editors_count_with_preregistration).to eq(2)
    end

    it 'counts retained new editors' do
      cu = CoursesUsers.find_by(course: active_course, user: new_editor)
      cu.update!(retained_after_course: true)

      described_class.new.perform
      stat = SystemStat.find_by(snapshot_date: Time.zone.today)
      expect(stat.retained_new_editors_count).to eq(1)
    end

    it 'counts active facilitators' do
      described_class.new.perform
      stat = SystemStat.find_by(snapshot_date: Time.zone.today)

      expect(stat.active_facilitators_count).to eq(1)
    end

    it 'generates wiki_stats breakdown' do
      cu = CoursesUsers.find_by(course: active_course, user: new_editor)
      cu.update!(retained_after_course: true)

      described_class.new.perform
      stat = SystemStat.find_by(snapshot_date: Time.zone.today)

      expect(stat.wiki_stats).to be_a(Hash)
      expect(stat.wiki_stats.keys).to include(wiki.domain)
      wiki_entry = stat.wiki_stats[wiki.domain]
      expect(wiki_entry['edits']).to eq(800)
      expect(wiki_entry['programs']).to eq(2)
      expect(wiki_entry['tracked_programs']).to eq(2)
      expect(wiki_entry['new_editors_with_preregistration']).to eq(2)
      expect(wiki_entry['retained_editors']).to eq(1)
    end

    context 'with edits and articles on a wiki that is not the home wiki' do
      let(:wikidata) { Wiki.get_or_create(language: nil, project: 'wikidata') }

      before do
        stub_wiki_validation
        create(:courses_wikis, course: active_course, wiki: wikidata)
        create(:course_wiki_timeslice, course: active_course, wiki:, revision_count: 7,
                                       start: 1.day.ago, end: Time.zone.now)
        create(:course_wiki_timeslice, course: active_course, wiki: wikidata, revision_count: 4,
                                       start: 1.day.ago, end: Time.zone.now)
        create(:course_wiki_timeslice, course: private_course, wiki:, revision_count: 100,
                                       start: 1.day.ago, end: Time.zone.now)
        create_new_article(active_course, wiki, 'Enwiki_article')
        create_new_article(active_course, wikidata, 'Q1')
        create_new_article(active_course, wikidata, 'Q2', deleted: true)
      end

      def create_new_article(course, article_wiki, title, deleted: false)
        article = create(:article, title:, wiki: article_wiki, deleted:)
        create(:articles_course, course:, article:, new_article: true, tracked: true)
      end

      it 'counts edits and articles created on the wiki where they were made' do
        described_class.new.perform
        stats = SystemStat.find_by(snapshot_date: Time.zone.today).wiki_stats

        # 7 from active_course's timeslices, plus archived_course's 300, which
        # has no timeslices and still counts toward its home wiki
        expect(stats[wiki.domain]['edits']).to eq(307)
        expect(stats[wiki.domain]['articles_created']).to eq(1)
        expect(stats[wikidata.domain]['edits']).to eq(4)
        expect(stats[wikidata.domain]['articles_created']).to eq(1)
      end

      it 'counts programs by home wiki and by tracked wiki' do
        described_class.new.perform
        stats = SystemStat.find_by(snapshot_date: Time.zone.today).wiki_stats

        expect(stats[wikidata.domain]['programs']).to eq(0)
        expect(stats[wikidata.domain]['tracked_programs']).to eq(1)
        expect(stats[wikidata.domain]['new_editors_with_preregistration']).to eq(0)
      end

      it 'uses the stored per-wiki edits for courses whose timeslices were purged' do
        stored = { 'edits_by_wiki' => { wiki.id => 20, wikidata.id => 3 } }
        create(:course_stats, course: archived_course, stats_hash: stored)

        described_class.new.perform
        stats = SystemStat.find_by(snapshot_date: Time.zone.today).wiki_stats

        expect(stats[wiki.domain]['edits']).to eq(27)
        expect(stats[wikidata.domain]['edits']).to eq(7)
      end
    end

    context 'when a course is purged' do
      it 'keeps crediting a course with no timeslices to its home wiki' do
        StoreTimesliceEditCounts.new(archived_course)

        described_class.new.perform
        stats = SystemStat.find_by(snapshot_date: Time.zone.today).wiki_stats
        expect(stats[wiki.domain]['edits']).to eq(800)
      end

      it 'keeps zero edits for a course whose timeslices had no counted edits' do
        article = create(:article, wiki:, deleted: true)
        create(:article_course_timeslice, course: archived_course, article:, revision_count: 5,
                                          tracked: true)
        StoreTimesliceEditCounts.new(archived_course)

        described_class.new.perform
        stats = SystemStat.find_by(snapshot_date: Time.zone.today).wiki_stats
        expect(archived_course.reload.course_stat.stats_hash['edits_by_wiki']).to eq({})
        expect(stats[wiki.domain]['edits']).to eq(500)
      end
    end

    it 'upserts when run twice on the same day' do
      described_class.new.perform
      described_class.new.perform
      expect(SystemStat.where(snapshot_date: Time.zone.today).count).to eq(1)
    end
  end
end
