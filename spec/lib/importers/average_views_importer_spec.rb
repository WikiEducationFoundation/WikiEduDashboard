# frozen_string_literal: true

require 'rails_helper'
require "#{Rails.root}/lib/importers/average_views_importer"
require "#{Rails.root}/lib/errors/update_service_error_helper"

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
  end

  after do
    travel_back
  end

  describe '.update_average_views' do
    it 'saves average page views on ArticlesCourses records' do
      VCR.use_cassette 'average_views' do
        described_class.update_average_views(ArticlesCourses.all)
      end
      expect(articles_course.reload.average_views).to be > 50
    end

    it 'does not save average views when insufficient time has passed since first revision' do
      VCR.use_cassette 'average_views' do
        described_class.update_average_views(ArticlesCourses.all)
      end
      expect(article_course_with_insufficient_rev_time.reload.average_views).to eq(nil)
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

    it 'does not update recently-updated records' do
      VCR.use_cassette 'average_views' do
        described_class.update_outdated_average_views(course)
      end
      expect(articles_course.reload.average_views).to eq(1)
      expect(article_course_never_updated.reload.average_views).to be > 1300
      expect(article_course_very_old.reload.average_views).to eq(0)
    end

    it 'does not update AC record if no first_revision' do
      VCR.use_cassette 'average_views' do
        described_class.update_outdated_average_views(course)
      end
      expect(article_without_first_revision.reload.average_views).to be_nil
      expect(article_without_first_revision.reload.average_views_updated_at).to be_nil
    end
  end

  describe 'when pageviews requests fail' do
    let(:update_service) do
      Class.new do
        include UpdateServiceErrorHelper

        def sentry_tags
          { update_service_id: 'update-uuid' }
        end
      end.new
    end

    def create_article_course(title)
      article = create(:article, title:)
      create(:articles_course, course:, article_id: article.id, first_revision: 10.days.ago)
    end

    def stub_pageviews(title)
      stub_request(:get, %r{/pageviews/per-article/.*/#{title}/daily/})
    end

    before do
      stub_pageviews('Selfie')
        .to_return(status: 200, body: { items: [{ views: 10 }, { views: 30 }] }.to_json)
      allow(Sentry).to receive(:capture_exception)
    end

    context 'when the API rate-limits the requests' do
      before do
        %w[Petrichor History].each do |title|
          create_article_course(title)
          stub_pageviews(title)
            .to_return(status: 429, body: { status: 429, title: 'Too Many Requests' }.to_json)
        end
      end

      it 'counts them as rate limited without reporting them to Sentry' do
        described_class.update_average_views(ArticlesCourses.all, update_service:)

        expect(update_service.too_many_requests_count).to eq(2)
        expect(update_service.error_count).to eq(0)
        expect(Sentry).not_to have_received(:capture_exception)
      end

      it 'still saves the average views of the articles that succeeded' do
        described_class.update_average_views(ArticlesCourses.all, update_service:)

        expect(articles_course.reload.average_views).to eq(20)
        failed = ArticlesCourses.joins(:article).where(articles: { title: %w[Petrichor History] })
        expect(failed.pluck(:average_views)).to eq([nil, nil])
      end
    end

    context 'when requests fail in different ways' do
      before do
        %w[Petrichor History Biology].each { |title| create_article_course(title) }
        stub_pageviews('Petrichor')
          .to_return(status: 400, body: { status: 400, title: 'Bad Request' }.to_json)
        stub_pageviews('History')
          .to_return(status: 400, body: { status: 400, title: 'Bad Request' }.to_json)
        stub_pageviews('Biology').to_raise(Errno::ETIMEDOUT)
      end

      it 'reports each kind of error once and counts every failure' do
        described_class.update_average_views(ArticlesCourses.all, update_service:)

        expect(update_service.error_count).to eq(3)
        expect(Sentry).to have_received(:capture_exception).twice
        expect(Sentry).to have_received(:capture_exception)
          .with(WikiPageviews::PageviewApiError,
                hash_including(level: 'error', tags: { update_service_id: 'update-uuid' }))
      end

      # The pageviews client used to return nil after its retries, which surfaced
      # as a NoMethodError instead of the network error.
      it 'reports a timeout as the network error, at warning level' do
        described_class.update_average_views(ArticlesCourses.all, update_service:)

        expect(Sentry).to have_received(:capture_exception)
          .with(Errno::ETIMEDOUT, hash_including(level: 'warning'))
      end

      it 'reports to Sentry when there is no update service' do
        described_class.update_average_views(ArticlesCourses.all)

        expect(articles_course.reload.average_views).to eq(20)
        expect(Sentry).to have_received(:capture_exception).twice
      end
    end
  end
end
