# frozen_string_literal: true

require 'rails_helper'
require "#{Rails.root}/lib/wiki_pageviews"

require "#{Rails.root}/lib/errors/update_service_error_helper"

class PageviewsTestUpdateService
  include UpdateServiceErrorHelper

  def initialize
    @course = OpenStruct.new(slug: "test-course-slug")
  end
end

describe WikiPageviews do
  describe '.average_views_from_date' do
    let(:start_date) { Date.new(2025, 8, 15) }
    let(:article) { create(:article, title:) }
    let(:subject) { described_class.new(article).average_views_from_date(start_date) }

    before { travel_to Date.new(2025, 8, 20) }

    after { travel_back }

    context 'for a popular article' do
      let(:title) { 'Facebook' }

      it 'returns the average page views' do
        VCR.use_cassette 'cached/wiki_pageviews/average_views_from_date' do
          expect(subject).to be_within(2000).of(19989.4)
        end
      end
    end

    context 'for an article with a slash in the title' do
      let(:title) { 'HIV/AIDS' }

      it 'returns the average page views' do
        VCR.use_cassette 'cached/wiki_pageviews/average_views_from_date' do
          expect(subject).to be_within(200).of(2148.4)
        end
      end
    end

    context 'for an article with an apostrophe in the title' do
      let(:title) { "Broussard's" }

      it 'returns the average page views' do
        VCR.use_cassette 'cached/wiki_pageviews/average_views_from_date' do
          expect(subject).to be_within(2).of(7.8)
        end
      end
    end

    context 'for an article with quote marks in the title' do
      let(:title) { '"Weird_Al"_Yankovic' }

      it 'returns the average page views' do
        VCR.use_cassette 'cached/wiki_pageviews/average_views_from_date' do
          expect(subject).to be_within(2000).of(20899.4)
        end
      end
    end

    context 'for an article with unicode characters in the title' do
      let(:title) { 'André_the_Giant' }

      it 'returns the average page views' do
        VCR.use_cassette 'cached/wiki_pageviews/average_views_from_date' do
          expect(subject).to be_within(500).of(5930.8)
        end
      end
    end

    context 'for a wikidata item' do
      let(:wikidata) { Wiki.get_or_create(language: nil, project: 'wikidata') }
      let(:article) { create(:article, title: 'Q42', wiki: wikidata) }

      before { stub_wiki_validation }

      it 'returns the average page views' do
        VCR.use_cassette 'cached/wiki_pageviews/average_views_from_date' do
          expect(subject).to be_within(15).of(89.0)
        end
      end
    end

    context 'for an article that does not exist' do
      let(:title) { 'THIS_IS_NOT_A_REAL_ARTICLE' }

      it 'returns 0' do
        VCR.use_cassette 'cached/wiki_pageviews/average_views_from_date' do
          expect(subject).to eq(0)
        end
      end
    end

    context 'for an article that exist but has no view data' do
      let(:article) { create(:article, title:, wiki:) }
      let(:wiki) { create(:wiki, project: 'wikisource', language: 'fr') }
      let(:title) { 'Voyages,_aventures_et_combats/Chapitre_18' }
      let(:subject) { described_class.new(article).average_views_from_date(start_date) }

      before { travel_to Date.new(2023, 10, 18) }

      after do
        travel_back
      end

      it 'returns 0' do
        VCR.use_cassette 'cached/wiki_pageviews/404_handling' do
          expect(subject).to eq(0)
        end
      end
    end

    context 'for an empty period of time' do
      let(:title) { 'Facebook' }
      let(:start_date) { Date.new(2025, 8, 23) }

      it 'returns 0' do
        expect(subject).to eq(0)
      end
    end

    context 'for a nil start date' do
      let(:title) { 'Facebook' }
      let(:start_date) { nil }

      it 'returns 0' do
        expect(subject).to eq(0)
      end
    end
    context 'when the API returns malformed JSON' do
      let(:title) { 'Facebook' }

      it 'logs the parsing error and returns nil' do
        update_service = PageviewsTestUpdateService.new
        pageviews = described_class.new(article, update_service:)
        allow(Net::HTTP).to receive(:get).and_return("{invalid json")

        result = nil
        expect do
          result = pageviews.average_views_from_date(start_date)
        end.to change(update_service, :error_count).by(1)

        expect(result).to be_nil
        expect(Net::HTTP).to have_received(:get).once
      end
    end

    context 'when the API returns an unexpected response structure' do
      let(:title) { 'Facebook' }

      it 'logs the API error and returns nil' do
        update_service = PageviewsTestUpdateService.new
        pageviews = described_class.new(article, update_service:)
        allow(Net::HTTP).to receive(:get).and_return('[]')

        result = nil
        expect do
          result = pageviews.average_views_from_date(start_date)
        end.to change(update_service, :error_count).by(1)

        expect(result).to be_nil
        expect(Net::HTTP).to have_received(:get).once
      end
    end

    context 'when the API returns invalid items data' do
      let(:title) { 'Facebook' }

      it 'logs the API error and returns nil' do
        update_service = PageviewsTestUpdateService.new
        pageviews = described_class.new(article, update_service:)
        allow(Net::HTTP).to receive(:get).and_return('{"items": {}}')

        expect do
          expect(pageviews.average_views_from_date(start_date)).to be_nil
        end.to change(update_service, :error_count).by(1)

        expect(Net::HTTP).to have_received(:get).once
      end
    end

    context "when the API request times out" do
      let(:title) { "Facebook" }

      it "logs the error after retrying and returns nil" do
        update_service = PageviewsTestUpdateService.new
        pageviews = described_class.new(article, update_service:)
        allow(Net::HTTP).to receive(:get).and_raise(Errno::ETIMEDOUT)

        result = nil
        expect do
          result = pageviews.average_views_from_date(start_date)
        end.to change(update_service, :error_count).by(1)

        expect(result).to be_nil
        expect(Net::HTTP).to have_received(:get).exactly(3).times
      end
    end
  end

end
