# frozen_string_literal: true

require 'rails_helper'

describe UpdateCourseWikiTimeslices do
  include TimeslicesHelpers
  describe 'UpdateCourseWikiTimeslices.run' do
    # Use basic_course to not override the end datetime with end_of_day
    let(:course) do
      create(:basic_course, start: '2018-11-24 00:00:00', end: '2018-11-30 23:55:00', flags:)
    end
    let(:enwiki) { Wiki.get_or_create(language: 'en', project: 'wikipedia') }
    let(:wikidata) { Wiki.get_or_create(language: nil, project: 'wikidata') }
    let(:updater) { described_class.new(course, UpdateDebugger.new(course)) }
    let(:subject) { updater.run(all_time: false) }
    let(:flags) { nil }
    let(:user) { create(:user, username: 'Ragesoss') }

    before do
      stub_wiki_validation
      stub_const('TimesliceManager::TIMESLICE_DURATION', 86400)
      travel_to Date.new(2018, 12, 1)
      course.campaigns << Campaign.first
      course.wikis << wikidata
      JoinCourse.new(course:, user:, role: 0)
    end

    after do
      travel_back
    end

    context 'when debugging is not enabled' do
      it 'posts no Sentry logs' do
        expect(Sentry).not_to receive(:capture_message)
        processed, reprocessed, reaggregated = VCR.use_cassette('course_wiki_timeslices_update') do
          subject
        end
        expect(processed).to eq(14)
        expect(reprocessed).to eq(0)
        expect(reaggregated).to eq(0)
      end
    end

    context 'when :debug_updates flag is set' do
      let(:flags) { { debug_updates: true } }

      def captured_update_steps
        messages = []
        allow(Sentry).to receive(:capture_message) do |message, **_opts|
          messages << message
        end
        VCR.use_cassette 'course_wiki_timeslices_update' do
          subject
        end
        messages.filter_map { |m| m[/#{Regexp.escape(course.title)} update: (.+)/, 1] }
      end

      it 'logs the reprocessing stage for every wiki' do
        steps = captured_update_steps
        expect(steps).to include("timeslices_reprocessed_#{enwiki.id}")
        expect(steps).to include("timeslices_reprocessed_#{wikidata.id}")
      end

      it 'logs the processing stage for every wiki' do
        steps = captured_update_steps
        expect(steps).to include("timeslices_processed_#{enwiki.id}")
        expect(steps).to include("timeslices_processed_#{wikidata.id}")
      end

      it 'does not log the ACUWT-specific stages when use_acuwt? is not set' do
        steps = captured_update_steps
        expect(steps).not_to(include(a_string_matching(/acuwt_timeslices_reprocessed_/)))
        expect(steps).not_to(include(a_string_matching(/timeslices_reaggregated_/)))
      end
    end

    context 'when there are revisions' do
      # Regression test for PEONY-392: a rate-limited fetch used to come back
      # empty and overwrite correct timeslice data with fewer revisions.
      it 'keeps already-imported timeslice data when Replica rate-limits a later update' do
        VCR.use_cassette 'course_wiki_timeslices_update' do
          described_class.new(course, UpdateDebugger.new(course)).run(all_time: false)
        end
        imported = course.course_wiki_timeslices.order(:wiki_id, :start)
                         .pluck(:wiki_id, :start, :revision_count, :mw_rev_count,
                                :character_sum, :last_mw_rev_datetime)
        expect(imported.sum { |row| row[2] }).to be_positive

        allow_any_instance_of(Replica).to receive(:sleep)
        stub_request(:any, %r{#{Replica::REPLICA_TOOL_URL}.*})
          .to_return(status: 429, body: '', headers: {})
        next_update = described_class.new(course.reload, UpdateDebugger.new(course))
        VCR.use_cassette 'course_wiki_timeslices_update' do
          expect { next_update.run(all_time: false) }.to raise_error(Replica::RateLimitedError)
        end

        after_rate_limit = course.course_wiki_timeslices.order(:wiki_id, :start)
                                 .pluck(:wiki_id, :start, :revision_count, :mw_rev_count,
                                        :character_sum, :last_mw_rev_datetime)
        expect(after_rate_limit).to eq(imported)
        expect(course.course_wiki_timeslices.where(needs_update: true)).to exist
      end

      # A server error or timeout used to come back as "no revisions": the
      # timeslice was recorded as empty and later updates started past it.
      it 'flags the timeslice for retry when Replica fails with a server error' do
        allow_any_instance_of(Replica).to receive(:sleep)
        allow(Sentry).to receive(:capture_exception)
        stub_request(:get, /revisions\.php.*start=20181124/).to_return(status: 500, body: '')

        VCR.use_cassette 'course_wiki_timeslices_update' do
          expect { subject }.to raise_error(Replica::RequestFailedError)
        end

        failed_day = course.course_wiki_timeslices.where(start: '2018-11-24', needs_update: true)
        expect(failed_day).to exist
        ingestion_start = TimesliceManager.new(course).get_ingestion_start_time_for_wiki(enwiki)
        expect(ingestion_start.to_date).to eq(Date.new(2018, 11, 24))
      end

      it 'updates article course timeslices caches' do
        VCR.use_cassette 'course_wiki_timeslices_update' do
          subject
        end

        # Check caches for mw_page_id 6901525
        article = Article.find_by(mw_page_id: 6901525)

        article_course_timeslices = ArticleCourseTimeslice.where(course:, article:)
        # Article course timeslice record was created for mw_page_id 6901525
        # timeslices for 2018-11-24 was created
        expect(article_course_timeslices.count).to eq(1)
        expect(article_course_timeslices.first.start).to eq('2018-11-24')
        # Article course timeslices caches were updated
        expect(article_course_timeslices.first.character_sum).to eq(427)
        expect(article_course_timeslices.first.references_count).to eq(-2)
        expect(article_course_timeslices.first.user_ids).to eq([user.id])
        expect(article_course_timeslices.first.first_revision)
          .to eq('2018-11-24 04:49:31')
      end

      it 'updates course user wiki timeslices caches' do
        VCR.use_cassette 'course_wiki_timeslices_update' do
          subject
        end

        # Check caches for course user
        course_user = CoursesUsers.find_by(course:, user:)
        # The course user caches were updated
        # All the revisions were done in mainspace = 0,
        # except for one revision in mainspace = 120, which is ommited
        # At least two course user timeslice records were updated

        # Course user timeslices caches were updated
        # For enwiki
        timeslice = course_user.course_user_wiki_timeslices.where(wiki: enwiki,
                                                                  start: '2018-11-24').first
        expect(timeslice.character_sum_ms).to eq(46)
        expect(timeslice.character_sum_us).to eq(0)
        expect(timeslice.character_sum_draft).to eq(0)
        expect(timeslice.revision_count).to eq(1)
        expect(timeslice.references_count).to eq(0)

        # For wikidata
        timeslice = course_user.course_user_wiki_timeslices.where(wiki: wikidata,
                                                                  start: '2018-11-24').first
        expect(timeslice.character_sum_ms).to eq(7867)
        expect(timeslice.character_sum_us).to eq(0)
        expect(timeslice.character_sum_draft).to eq(0)
        expect(timeslice.revision_count).to eq(27)
        expect(timeslice.references_count).to eq(-2)
      end

      it 'updates course wiki timeslices caches' do
        VCR.use_cassette 'course_wiki_timeslices_update' do
          subject
        end
        # 14 course wiki timeslices records were created: 7 for enwiki and 7 for wikidata
        expect(course.course_wiki_timeslices.count).to eq(14)

        # Course wiki timeslices caches were updated
        # For enwiki
        timeslice = course.course_wiki_timeslices.where(wiki: enwiki,
                                                        start: '2018-11-29').first
        expect(timeslice.character_sum).to eq(78)
        expect(timeslice.references_count).to eq(0)
        expect(timeslice.revision_count).to eq(1)
        expect(timeslice.last_mw_rev_datetime).to eq('20181129180841'.to_datetime)
        expect(timeslice.stats).to be_empty

        # For wikidata
        timeslice = course.course_wiki_timeslices.where(wiki: wikidata,
                                                        start: '2018-11-24').first
        expect(timeslice.character_sum).to eq(7867)
        expect(timeslice.references_count).to eq(-2)
        expect(timeslice.revision_count).to eq(27)
        expect(timeslice.last_mw_rev_datetime).to eq('20181124045740'.to_datetime)
        expect(timeslice.stats['references removed']).to eq(2)
      end

      it 'rolls back the updates if something goes wrong' do
        allow(Sentry).to receive(:capture_message)
        # Stub out update_course_wiki_timeslices to raise an error
        allow(CourseWikiTimeslice).to receive(:update_course_wiki_timeslices)
          .and_raise(StandardError, 'Simulated failure')

        VCR.use_cassette 'course_wiki_timeslices_update' do
          subject
        end

        # only fails for timeslices with new data
        expect(Sentry).to have_received(:capture_message).exactly(3).times

        # last_mw_rev_datetime wasn't updated
        timeslice = course.course_wiki_timeslices.where(wiki: enwiki, start: '2018-11-29').first
        expect(timeslice.last_mw_rev_datetime).to be_nil
        # timeslice was set as needs_update
        expect(timeslice.needs_update).to eq(true)
        # course user wiki timeslice was rolled backed
        cuw_timeslice = course.course_user_wiki_timeslices.where(wiki: enwiki, start: '2018-11-29')
        expect(cuw_timeslice.size).to eq(0)

        # last_mw_rev_datetime wasn't updated
        timeslice = course.course_wiki_timeslices.where(wiki: enwiki, start: '2018-11-24').first
        expect(timeslice.last_mw_rev_datetime).to be_nil
        # timeslice was set as needs_update
        expect(timeslice.needs_update).to eq(true)
        # course user wiki timeslice was rolled backed
        cuw_timeslice = course.course_user_wiki_timeslices.where(wiki: enwiki, start: '2018-11-24')
        expect(cuw_timeslice.size).to eq(0)

        # last_mw_rev_datetime wasn't updated
        timeslice = course.course_wiki_timeslices.where(wiki: wikidata, start: '2018-11-24').first
        expect(timeslice.last_mw_rev_datetime).to be_nil
        # timeslice was set as needs_update
        expect(timeslice.needs_update).to eq(true)
        # course user wiki timeslice was rolled backed
        cuw_timeslice = course.course_user_wiki_timeslices
                              .where(wiki: wikidata, start: '2018-11-24')
        expect(cuw_timeslice.size).to eq(0)
      end

      it 'stops the whole course update after one Replica rate-limit error, ' \
         'instead of retrying every remaining timeslice into the same storm' do
        # UpdateCourseWikiTimeslices itself doesn't catch or report this --
        # UpdateCourseStats does, once, no matter which Replica-touching step
        # of the course update hit the limit (see its own spec). Here we only
        # confirm the error propagates instead of being swallowed, and that
        # the one timeslice mid-flight is left flagged for retry.
        allow(Sentry).to receive(:capture_message)
        fake_response = double('response', code: '429', body: 'rate limited') # rubocop:disable RSpec/VerifiedDoubles
        allow(fake_response).to receive(:[]).with('Retry-After').and_return(nil)
        allow(CourseWikiTimeslice).to receive(:update_course_wiki_timeslices)
          .and_raise(Replica::RateLimitedError.new(fake_response))

        expect do
          VCR.use_cassette 'course_wiki_timeslices_update' do
            subject
          end
        end.to raise_error(Replica::RateLimitedError)

        expect(Sentry).not_to have_received(:capture_message)

        # Exactly the one timeslice being processed when the limit hit is
        # flagged for retry next cycle -- not every timeslice that would,
        # under the old behavior, have gone on to hit the same rate limit.
        flagged = course.course_wiki_timeslices.where(needs_update: true)
        expect(flagged.count).to eq(1)

        # Every course_user_wiki_timeslice remains untouched (none rolled
        # back, because none were ever attempted after the first failure).
        expect(course.course_user_wiki_timeslices.count).to eq(0)
      end

      it 'flags a split timeslice\'s new halves for retry, not the parent ' \
         'row a rate-limit error finds already replaced by them' do
        stub_const('SplitTimeslice::REVISION_THRESHOLD', 10)
        allow(Sentry).to receive(:capture_message)
        fake_response = double('response', code: '429', body: 'rate limited') # rubocop:disable RSpec/VerifiedDoubles
        allow(fake_response).to receive(:[]).with('Retry-After').and_return(nil)
        # Only wikidata's revision count (27, over the stubbed threshold)
        # triggers a split; raise only for it, so enwiki's timeslices
        # process normally first and the split is already in place by the
        # time the rate limit hits.
        allow(CourseWikiTimeslice).to receive(:update_course_wiki_timeslices)
          .and_wrap_original do |original, *args|
          raise Replica::RateLimitedError.new(fake_response) if args[1] == wikidata

          original.call(*args)
        end

        expect do
          VCR.use_cassette 'course_wiki_timeslices_update' do
            subject
          end
        end.to raise_error(Replica::RateLimitedError)

        # UpdateCourseStats reports this once, one level up (see its own spec).
        expect(Sentry).not_to have_received(:capture_message)

        # The whole-day parent timeslice was deleted by the split before the
        # rate limit ever hit -- t.update(needs_update: true) on that stale
        # record is a silent no-op, not an error.
        parent = course.course_wiki_timeslices.where(wiki: wikidata, start: '2018-11-24 00:00:00',
                                                      end: '2018-11-25 00:00:00')
        expect(parent.count).to eq(0)

        # Its replacement leaves, created with needs_update already true,
        # carry the actual retry signal instead.
        leaves = course.course_wiki_timeslices.where(wiki: wikidata)
                       .where('start >= ? AND start < ?',
                              '2018-11-24 00:00:00', '2018-11-25 00:00:00')
        expect(leaves.count).to be > 1
        expect(leaves.pluck(:needs_update)).to all(eq(true))

        # The course-level abort stopped before reaching wikidata's later
        # days -- they were never attempted, so they're untouched.
        later_days = course.course_wiki_timeslices.where(wiki: wikidata)
                           .where('start >= ?', '2018-11-25 00:00:00')
        expect(later_days.pluck(:needs_update)).to all(eq(false))
      end

      it 'fetches revisions up to end date' do
        expected_dates = [
          %w[20181124000000 20181125000000],
          %w[20181125000000 20181126000000],
          %w[20181126000000 20181127000000],
          %w[20181127000000 20181128000000],
          %w[20181128000000 20181129000000],
          %w[20181129000000 20181130000000],
          %w[20181130000000 20181201000000]
        ]

        expected_wikis = [enwiki, wikidata]

        expected_dates.each do |start_time, end_time|
          expected_wikis.each do |wiki|
            expect_any_instance_of(CourseRevisionUpdater)
              .to receive(:fetch_revisions_for_course_wiki)
              .with(wiki, start_time.to_datetime, end_time.to_datetime)
              .once
              .and_call_original
          end
        end

        VCR.use_cassette 'course_wiki_timeslices_update' do
          subject
        end
      end

      it 'never reprocess future timeslices' do
        TimesliceManager.new(course).create_timeslices_for_new_course_wiki_records(course.wikis)

        # Set one timeslice with last_mw_rev_datetime different from nil to be the ingestion start
        CourseWikiTimeslice.find_by(course:, wiki: enwiki, start: '2018-11-26 00:00:00')
                           .update(last_mw_rev_datetime: '2018-11-26 14:05:30')

        # Set two future timeslices as needs_update
        CourseWikiTimeslice.find_by(course:, wiki: enwiki, start: '2018-11-29 00:00:00')
                           .update(needs_update: true)
        CourseWikiTimeslice.find_by(course:, wiki: enwiki, start: '2018-11-30 00:00:00')
                           .update(needs_update: true)

        # fetch_revisions_for_course_wiki gets called 12 times:
        # 0 for reprocessing + 5 from [2018-11-26, 2018-11-30] for wikipedia
        # + 7 from [2018-11-24, 2018-11-30] for wikidata
        expect_any_instance_of(CourseRevisionUpdater).to receive(:fetch_revisions_for_course_wiki)
          .exactly(12).times.and_call_original

        VCR.use_cassette 'course_wiki_timeslices_update' do
          updater.run(all_time: false)
        end
      end

      it 'never process the same timeslice twice' do
        TimesliceManager.new(course).create_timeslices_for_new_course_wiki_records(course.wikis)

        # Set one timeslice with last_mw_rev_datetime different from nil to be the ingestion start
        CourseWikiTimeslice.find_by(course:, wiki: enwiki, start: '2018-11-26 00:00:00')
                           .update(last_mw_rev_datetime: '2018-11-26 14:05:30')

        # Set current and past timeslices as needs_update
        CourseWikiTimeslice.find_by(course:, wiki: enwiki, start: '2018-11-26 00:00:00')
                           .update(needs_update: true)
        CourseWikiTimeslice.find_by(course:, wiki: enwiki, start: '2018-11-25 00:00:00')
                           .update(needs_update: true)

        # fetch_revisions_for_course_wiki gets called 13 times:
        # 2 for reprocessing + 4 from [2018-11-27, 2018-11-30] for wikipedia
        # + 7 from [2018-11-24, 2018-11-30] for wikidata
        expect_any_instance_of(CourseRevisionUpdater).to receive(:fetch_revisions_for_course_wiki)
          .exactly(13).times.and_call_original

        VCR.use_cassette 'course_wiki_timeslices_update' do
          updater.run(all_time: false)
        end
      end
    end

    context 'when reprocessing a wikidata timeslice with no new revisions' do
      before do
        TimesliceManager.new(course).create_timeslices_for_new_course_wiki_records(course.wikis)
        # Mark the first wikidata timeslice for reprocessing
        course.course_wiki_timeslices.where(wiki: wikidata).first
              .update(needs_update: true)
        # Simulate no new revisions for any wiki or timeslice
        allow_any_instance_of(CourseRevisionUpdater)
          .to receive(:fetch_revisions_for_course_wiki) do |_instance, wiki, ts_start, ts_end|
            { wiki => { start: ts_start, end: ts_end, new_data: false, revisions: [] } }
          end
      end

      it 'fetches wikidata stats even when there are no new revisions' do
        expect_any_instance_of(UpdateWikidataStatsTimeslice)
          .to receive(:update_revisions_with_stats)
          .and_return([])
        subject
      end
    end

    context 'when there is no point in importing revisions' do
      before do
        CoursesUsers.find_by(course:, user:).destroy
        # Create timeslices
        TimesliceManager.new(course).create_timeslices_for_new_course_wiki_records(course.wikis)
        # Set timeslices to reprocess
        course.course_wiki_timeslices.where(wiki: enwiki)
              .first.update(revision_count: 15,
                            mw_rev_count: 15,
                            last_mw_rev_datetime: '2018-11-24 10:25:00',
                            needs_update: true)
        course.course_wiki_timeslices.where(wiki: wikidata)
              .first.update(revision_count: 15,
                            mw_rev_count: 15,
                            last_mw_rev_datetime: '2018-11-24 10:25:00',
                            stats: { 'total revisions:': 15 },
                            needs_update: true)
      end

      it 'does not fail and logs no errors' do
        VCR.use_cassette 'course_wiki_timeslices_update' do
          expect(Sentry).not_to receive(:capture_message)
          subject
        end
      end

      it 'cleans old caches' do
        VCR.use_cassette 'course_wiki_timeslices_update' do
          subject
          enwiki_timeslice = course.course_wiki_timeslices.where(wiki: enwiki).first
          expect(enwiki_timeslice.revision_count).to eq(0)
          expect(enwiki_timeslice.needs_update).to eq(false)
          expect(enwiki_timeslice.last_mw_rev_datetime).to eq(nil)
          wikidata_timeslice = course.course_wiki_timeslices.where(wiki: wikidata).first
          expect(wikidata_timeslice.revision_count).to eq(0)
          expect(wikidata_timeslice.needs_update).to eq(false)
          expect(wikidata_timeslice.last_mw_rev_datetime).to eq(nil)
          expect(wikidata_timeslice.stats).to be_empty
        end
      end
    end

    context 'when course start and end dates are future' do
      before do
        travel_to Date.new(2017, 12, 1)
      end

      after do
        travel_back
      end

      it 'does not fail' do
        VCR.use_cassette('course_wiki_timeslices_update') { subject }
        expect(course.course_wiki_timeslices.count).to eq(14)
      end
    end

    context 'when a full update is required' do
      before do
        course.update(needs_update: true)
      end

      it 'sets needs_update to false if update is successful' do
        VCR.use_cassette 'course_wiki_timeslices_update' do
          updater.run(all_time: true)
        end
        expect(course.needs_update).to eq(false)
        expect(course.course_wiki_timeslices.where(needs_update: true).count).to eq(0)
      end

      it 'sets needs_update to false even if the update fails' do
        # Stub something to raise an error
        allow_any_instance_of(CourseRevisionUpdater).to receive(:fetch_revisions_for_course_wiki)
          .and_raise(StandardError, 'simulate failure')

        # Rescue the expected error to prevent spec from failing
        begin
          updater.run(all_time: true)
        rescue StandardError
          expect(course.needs_update).to eq(false)
          expect(course.course_wiki_timeslices.where(needs_update: true).count).to be > 0
        end
      end
    end

    context 'when use_acuwt? flag is set' do
      let(:article_id) { 12345 }

      before do
        course.add_flag(key: :use_acuwt)
        allow_any_instance_of(CourseRevisionUpdater)
          .to receive(:fetch_revisions_for_course_wiki) do |_instance, wiki, ts_start, ts_end|
            if wiki == enwiki
              revision = RevisionOnMemory.new(article_id:, user_id: user.id, scoped: true)
              { wiki => { start: ts_start, end: ts_end, new_data: true, revisions: [revision] } }
            else
              { wiki => { start: ts_start, end: ts_end, new_data: false, revisions: [] } }
            end
          end
        allow_any_instance_of(CourseRevisionUpdater).to receive(:fetch_scores_for_revisions)
        allow_any_instance_of(SplitTimeslice).to receive(:maybe_split).and_return([false, nil])
        allow(RevisionScanner).to receive(:schedule_revision_checks)
        allow(CourseWikiTimeslice).to receive(:update_course_wiki_timeslices)
        allow(ArticleCourseTimeslice).to receive(:bulk_update_from_acuwt)
        allow(CourseUserWikiTimeslice).to receive(:update_from_acuwt)
      end

      it 'calls ArticleCourseTimeslice.bulk_update_from_acuwt for revised timeslices' do
        expect(ArticleCourseTimeslice).to receive(:bulk_update_from_acuwt)
          .with(course, enwiki, anything, anything).at_least(:once)
        subject
      end

      it 'calls CourseUserWikiTimeslice.update_from_acuwt for users in revised timeslices' do
        expect(CourseUserWikiTimeslice).to receive(:update_from_acuwt)
          .with(course, [user.id], enwiki, anything, anything).at_least(:once)
        subject
      end

      it 'does not call the legacy article_course_timeslices updater' do
        expect(ArticleCourseTimeslice).not_to receive(:update_article_course_timeslices)
        subject
      end

      it 'does not call the legacy course_user_wiki_timeslices updater' do
        expect(CourseUserWikiTimeslice).not_to receive(:update_course_user_wiki_timeslices)
        subject
      end

      context 'when some timeslices need reaggregation' do
        before do
          # Override parent stub so normal processing never calls update_cache_from_acuwt
          # (which would reset needs_reaggregation = false before reaggregation runs).
          allow_any_instance_of(CourseRevisionUpdater)
            .to receive(:fetch_revisions_for_course_wiki) do |_instance, wiki, ts_start, ts_end|
              { wiki => { start: ts_start, end: ts_end, new_data: false, revisions: [] } }
            end
          TimesliceManager.new(course).create_timeslices_for_new_course_wiki_records(course.wikis)
          course.course_wiki_timeslices.where(wiki: enwiki).first(2)
                .each { |cwt| cwt.update(needs_reaggregation: true, needs_update: false) }
        end

        it 'returns the count of reaggregated timeslices' do
          _, _, reaggregated = subject
          expect(reaggregated).to eq(2)
        end
      end

      context 'when :debug_updates flag is also set' do
        before { course.add_flag(key: :debug_updates) }

        def captured_update_steps
          messages = []
          allow(Sentry).to receive(:capture_message) do |message, **_opts|
            messages << message
          end
          subject
          messages.filter_map { |m| m[/#{Regexp.escape(course.title)} update: (.+)/, 1] }
        end

        it 'logs the ACUWT reprocessing stage for every wiki' do
          steps = captured_update_steps
          expect(steps).to include("acuwt_timeslices_reprocessed_#{enwiki.id}")
          expect(steps).to include("acuwt_timeslices_reprocessed_#{wikidata.id}")
        end

        it 'logs the reaggregation stage for every wiki' do
          steps = captured_update_steps
          expect(steps).to include("timeslices_reaggregated_#{enwiki.id}")
          expect(steps).to include("timeslices_reaggregated_#{wikidata.id}")
        end
      end
    end
  end

  describe 'empty-gap precheck' do
    # A dormant course: the ingestion watermark (last recorded revision) is
    # weeks behind the end of the scan range, so the range exceeds
    # GAP_PRECHECK_THRESHOLD and the wide-window precheck kicks in.
    let(:course) do
      create(:basic_course, start: '2018-10-01 00:00:00', end: '2018-11-30 23:55:00')
    end
    let(:enwiki) { Wiki.get_or_create(language: 'en', project: 'wikipedia') }
    let(:updater) { described_class.new(course, UpdateDebugger.new(course)) }
    let(:user) { create(:user, username: 'Ragesoss') }
    let(:fetched_slice_days) { [] }
    let(:watermark_day) { '2018-10-10' }

    before do
      stub_const('TimesliceManager::TIMESLICE_DURATION', 86400)
      travel_to Date.new(2018, 12, 1)
      # Without a campaign the course isn't approved, the student can't join,
      # and no_point_in_importing_revisions? would skip the precheck entirely.
      course.campaigns << Campaign.first
      JoinCourse.new(course:, user:, role: 0)
      TimesliceManager.new(course).create_timeslices_for_new_course_wiki_records(course.wikis)
      CourseWikiTimeslice.find_by(course:, wiki: enwiki, start: "#{watermark_day} 00:00:00")
                         .update(last_mw_rev_datetime: "#{watermark_day} 14:05:30")
      allow_any_instance_of(CourseRevisionUpdater)
        .to receive(:fetch_revisions_for_course_wiki) do |_instance, wiki, ts_start, ts_end|
          fetched_slice_days << ts_start.strftime('%Y-%m-%d')
          { wiki => { start: ts_start, end: ts_end, new_data: false, revisions: [] } }
        end
    end

    after do
      travel_back
    end

    context 'when the wide query finds no revisions in the gap' do
      it 'fetches only the watermark timeslice' do
        expect_any_instance_of(Replica).to receive(:get_revisions_raw).once.and_return([])
        processed, = updater.run(all_time: false)
        expect(fetched_slice_days).to eq([watermark_day])
        expect(processed).to eq(1)
      end
    end

    context 'when the wide query finds revisions in some timeslices' do
      it 'fetches those timeslices plus the watermark timeslice' do
        allow_any_instance_of(Replica).to receive(:get_revisions_raw)
          .and_return([{ 'rev_timestamp' => '20181120103000' },
                       { 'rev_timestamp' => '20181125235959' }])
        processed, = updater.run(all_time: false)
        expect(fetched_slice_days).to contain_exactly(watermark_day, '2018-11-20', '2018-11-25')
        expect(processed).to eq(3)
      end
    end

    context 'when the wide query fails' do
      it 'falls back to fetching every timeslice in the range' do
        allow_any_instance_of(Replica).to receive(:get_revisions_raw).and_return(nil)
        processed, = updater.run(all_time: false)
        # 52 daily timeslices from 2018-10-10 through 2018-11-30
        expect(fetched_slice_days.count).to eq(52)
        expect(processed).to eq(52)
      end
    end

    context 'when there is no point importing revisions for the course' do
      it 'fetches only the watermark timeslice without a precheck query' do
        # Every per-timeslice fetch short-circuits before reaching Replica, so
        # the precheck can't find anything and shouldn't spend a query looking.
        allow_any_instance_of(CourseRevisionUpdater)
          .to receive(:no_point_in_importing_revisions?).and_return(true)
        expect_any_instance_of(Replica).not_to receive(:get_revisions_raw)
        processed, = updater.run(all_time: false)
        expect(fetched_slice_days).to eq([watermark_day])
        expect(processed).to eq(1)
      end
    end

    context 'when a full update runs (all_time)' do
      it 'skips slices whose revisions vanished on-wiki, because the wipe already cleared them' do
        # The all_time range starts at the course start, before the watermark,
        # so a slice with recorded revisions sits mid-range. Its on-wiki
        # revisions have all since been deleted: Replica reports nothing
        # anywhere. Skipping it is safe only because recreate_timeslices has
        # already deleted and recreated every timeslice — this example pins
        # that invariant by asserting the recorded data is actually gone.
        CourseWikiTimeslice.find_by(course:, wiki: enwiki, start: '2018-11-05 00:00:00')
                           .update(mw_rev_count: 5, revision_count: 5, character_sum: 1000,
                                   last_mw_rev_datetime: '2018-11-05 12:00:00')
        allow_any_instance_of(Replica).to receive(:get_revisions_raw).and_return([])
        updater.run(all_time: true)
        # Only the range's first slice gets fetched (via the reprocess loop);
        # every later slice is fresh and empty, so the precheck skips it.
        expect(fetched_slice_days).to eq(['2018-10-01'])
        slice = CourseWikiTimeslice.find_by(course:, wiki: enwiki, start: '2018-11-05 00:00:00')
        expect(slice.last_mw_rev_datetime).to be_nil
        expect(slice.character_sum).to eq(0)
        expect(slice.revision_count).to eq(0)
      end
    end

    context 'when the scan range is within the threshold' do
      # A three-week backlog — e.g. from queue latency — stays under the
      # threshold and on the plain per-timeslice path.
      let(:watermark_day) { '2018-11-10' }

      it 'fetches every timeslice without a precheck query' do
        expect_any_instance_of(Replica).not_to receive(:get_revisions_raw)
        processed, = updater.run(all_time: false)
        # 21 daily timeslices from 2018-11-10 through 2018-11-30
        expect(fetched_slice_days.count).to eq(21)
        expect(processed).to eq(21)
      end
    end
  end

  describe 'adaptive timeslice splitting strategy' do
    let(:start) { '2025-08-26 17:00:00'.to_datetime }
    let(:end_date) { '2025-08-27 17:00:00'.to_datetime }
    # Use basic_course to not override dates
    let(:course) { create(:basic_course, start:, end: end_date) }
    let(:wiki) { Wiki.get_or_create(language: nil, project: 'wikidata') }
    let(:enwiki) { Wiki.get_or_create(language: 'en', project: 'wikipedia') }
    let(:updater) { described_class.new(course, UpdateDebugger.new(course)) }
    let(:user) { create(:user, username: 'Rizall 91202') }
    let(:subject) { updater.run(all_time: false) }

    before do
      stub_wiki_validation
      course.wikis << wiki
      course.wikis.delete(enwiki)
      course.campaigns << Campaign.first
      JoinCourse.new(course:, user:, role: 0)
    end

    context 'when revisions exceed threshold' do
      let(:path) { 'spec/support/split_timeslices/over_threshold/' }

      before do
        stub_const('SplitTimeslice::REVISION_THRESHOLD', 10)
      end

      it 'splits the timeslice recursively' do
        VCR.use_cassette 'split_timeslices/over_threshold' do
          subject
        end
        compare_course_wiki_timeslices(course, path)
        compare_article_course_timeslices(course, path)
        compare_course_user_wiki_timeslices(course, path)
      end
    end

    context 'when revisions do not exceed threshold' do
      let(:path) { 'spec/support/split_timeslices/under_threshold/' }

      it 'does not split the timeslice' do
        VCR.use_cassette 'split_timeslices/under_threshold' do
          subject
        end
        compare_course_wiki_timeslices(course, path)
        compare_article_course_timeslices(course, path)
        compare_course_user_wiki_timeslices(course, path)
      end
    end
  end
end
