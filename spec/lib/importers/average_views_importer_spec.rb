# frozen_string_literal: true

require 'rails_helper'
require "#{Rails.root}/lib/importers/average_views_importer"

describe AverageViewsImporter do
  let(:article) { create(:article, title: 'Selfie') }
  let(:article4) { create(:article, title: 'Mathematics') }
  let(:course) { create(:course) }

  let(:articles_course) do
    create(:articles_course, course:, article_id: article.id, average_views: 1,
    average_views_updated_at: 1.day.ago, first_revision: 10.days.ago)
  end

  let(:article_course_with_insufficient_rev_time) do
    create(:articles_course, course:, article_id: article4.id, average_views: nil,
           average_views_updated_at: nil, first_revision: 1.day.ago)
  end

  before do
    travel_to Date.new(2025, 8, 28)
    articles_course
    article_course_with_insufficient_rev_time
    stub_request(:get, %r{/Selfie/daily/})
      .to_return(body: '{"items": [{"views": 60}, {"views": 80}]}')
  end

  after do
    travel_back
  end

  describe '.update_average_views' do
    it 'saves average page views on ArticlesCourses records' do
      described_class.update_average_views(ArticlesCourses.all)
      expect(articles_course.reload.average_views).to eq(70)
    end

    it 'does not save average views when insufficient time has passed since first revision' do
      described_class.update_average_views(ArticlesCourses.all)
      expect(article_course_with_insufficient_rev_time.reload.average_views).to eq(nil)
    end

    context 'when pageviews requests fail' do
      before { allow(Sentry).to receive(:capture_exception) }

      it 'preserves the previous average and timestamp while saving successful results' do
        other = create(:articles_course, course:, article: create(:article, title: 'History'),
                                        first_revision: 10.days.ago)
        allow(Net::HTTP).to receive(:get) do |uri|
          raise Errno::ECONNRESET if uri.path.include?('/Selfie/')
          '{"items": [{"views": 42}]}'
        end

        original_updated_at = articles_course.average_views_updated_at
        described_class.update_average_views([articles_course, other])

        expect(articles_course.reload.average_views).to eq(1)
        expect(articles_course.average_views_updated_at).to eq(original_updated_at)
        expect(other.reload.average_views).to eq(42)
        expect(Sentry).to have_received(:capture_exception).with(an_instance_of(Errno::ECONNRESET),
                                                                 anything)
      end

      it 'reports one event per error class on the calling thread before saving' do
        records = %w[First Second Third].map do |title|
          create(:articles_course, course:, article: create(:article, title:),
                                   first_revision: 10.days.ago)
        end
        allow(Net::HTTP).to receive(:get) do |uri|
          raise RuntimeError if uri.path.include?('/Third/')
          raise Net::ReadTimeout
        end
        events = []
        allow(Sentry).to receive(:capture_exception) do |error, level:, extra:, **|
          events << [Thread.current, error.class, level, extra[:new_errors_count]]
        end
        allow(ArticlesCourses).to receive(:update).and_raise(ActiveRecord::StatementInvalid)

        expect { described_class.update_average_views(records) }
          .to raise_error(ActiveRecord::StatementInvalid)
        expect(events).to contain_exactly([Thread.current, Net::ReadTimeout, 'warning', 2],
                                          [Thread.current, RuntimeError, 'error', 1])
      end
    end
  end

  describe '.update_outdated_average_views' do
    let!(:article1) do
      create(:article, title: 'Petrichor')
    end

    let!(:article_course_never_updated) do
      create(:articles_course, course:, article_id: article1.id,
      average_views: 0, average_views_updated_at: nil, first_revision: 10.days.ago)
    end

    let(:article2) do
      create(:article, title: 'ObsoleteTech')
    end

    let!(:article_course_very_old) do
      create(:articles_course, course:, article_id: article2.id, average_views: 1,
      average_views_updated_at: 2.months.ago, first_revision: 10.days.ago)
    end

    let(:article3) { create(:article, title: 'History') }

    let!(:article_without_first_revision) do
      create(:articles_course, course:, article_id: article3.id)
    end

    before do
      stub_request(:get, %r{/Petrichor/daily/}).to_return(body: '{"items": [{"views": 1450}]}')
      stub_request(:get, %r{/ObsoleteTech/daily/}).to_return(status: 404, body: '{"status": 404}')
    end

    it 'does not update recently-updated records' do
      described_class.update_outdated_average_views(course)
      expect(articles_course.reload.average_views).to eq(1)
      expect(article_course_never_updated.reload.average_views).to eq(1450)
      expect(article_course_very_old.reload.average_views).to eq(0)
      expect(article_course_very_old.average_views_updated_at).to eq(Time.zone.today)
    end

    it 'does not update AC record if no first_revision' do
      described_class.update_outdated_average_views(course)
      expect(article_without_first_revision.reload.average_views).to be_nil
      expect(article_without_first_revision.reload.average_views_updated_at).to be_nil
    end
  end
end
