# frozen_string_literal: true

require 'rails_helper'

describe Query::RankedArticlesCoursesQuery do
  let(:course) { create(:course) }
  let(:kept) { create(:article, title: 'Kept') }
  let(:deleted) { create(:article, title: 'Deleted', deleted: true) }
  let(:query) do
    described_class.new(courses: Course.where(id: course.id), per_page: 25, offset: 0,
                        too_many: false, sort_column:, sort_direction:)
  end
  let(:sort_column) { nil }
  let(:sort_direction) { nil }

  before do
    create(:articles_course, course:, article: deleted, tracked: true, character_sum: 500)
    create(:articles_course, course:, article: kept, tracked: true, character_sum: 100)
  end

  it 'ranks an article ahead of a deleted one, whatever their characters' do
    expect(query.scope.map(&:article_id)).to eq([kept.id, deleted.id])
  end

  context 'sorted by char_added (default campaign articles sort)' do
    let(:sort_column) { 'char_added' }
    let(:sort_direction) { 'DESC' }

    it 'still ranks live articles ahead of deleted ones' do
      expect(query.scope.map(&:article_id)).to eq([kept.id, deleted.id])
    end
  end

  context 'sorted by wiki (lang_project)' do
    let(:sort_column) { 'lang_project' }
    let(:sort_direction) { 'asc' }
    let(:fr_wiki) { Wiki.get_or_create(language: 'fr', project: 'wikipedia') }
    let(:de_wiki) { Wiki.get_or_create(language: 'de', project: 'wikipedia') }
    let(:fr_article) { create(:article, title: 'FrArticle', wiki: fr_wiki) }
    let(:de_article) { create(:article, title: 'DeArticle', wiki: de_wiki) }

    before do
      create(:articles_course, course:, article: fr_article, tracked: true)
      create(:articles_course, course:, article: de_article, tracked: true)
    end

    it 'ranks by wiki language and project' do
      ids = query.scope.map(&:article_id)
      expect(ids.index(de_article.id)).to be < ids.index(fr_article.id)
    end
  end

  context 'sorted by course (course_title)' do
    let(:sort_column) { 'course_title' }
    let(:sort_direction) { 'asc' }
    let(:alpha_course) { create(:course, slug: 'Alpha/Course_(2025)', school: 'Alpha') }
    let(:zeta_course) { create(:course, slug: 'Zeta/Course_(2025)', school: 'Zeta') }
    let(:alpha_article) { create(:article, title: 'AlphaArticle') }
    let(:zeta_article) { create(:article, title: 'ZetaArticle') }

    before do
      create(:articles_course, course: zeta_course, article: zeta_article, tracked: true)
      create(:articles_course, course: alpha_course, article: alpha_article, tracked: true)
    end

    it 'ranks by course slug' do
      result = described_class.new(
        courses: Course.where(id: [alpha_course.id, zeta_course.id]),
        per_page: 25, offset: 0, too_many: false,
        sort_column:, sort_direction:
      )
      expect(result.scope.map(&:article_id)).to eq([alpha_article.id, zeta_article.id])
    end

    it 'works alongside a school filter without duplicate table joins' do
      result = described_class.new(
        courses: Course.where(id: [alpha_course.id, zeta_course.id]),
        per_page: 25, offset: 0, too_many: false,
        school: ['Alpha'], sort_column:, sort_direction:
      )
      expect(result.scope.map(&:article_id)).to eq([alpha_article.id])
    end
  end

  context 'sorted by title' do
    let(:sort_column) { 'title' }
    let(:sort_direction) { 'asc' }

    it 'ranks by the title' do
      expect(query.scope.map(&:article_id)).to eq([deleted.id, kept.id])
    end
  end

  context 'sorted by views' do
    let(:sort_column) { 'view_sum' }
    let(:sort_direction) { 'desc' }
    let(:recent) { create(:article, title: 'Recent', average_views: 1.0) }
    let(:inherited) { create(:article, title: 'Inherited', average_views: 4.0) }
    let(:historical) { create(:article, title: 'Historical') }

    before do
      # 10 days at 5 views a day; the articles_courses average wins over the article's
      create(:articles_course, course:, article: recent, tracked: true,
                               first_revision: 10.days.ago, average_views: 5.0)
      # 100 days at the article's 4 views a day, there being no articles_courses average
      create(:articles_course, course:, article: inherited, tracked: true,
                               first_revision: 100.days.ago)
      # no first revision, so the stored view_count stands in
      create(:articles_course, course:, article: historical, tracked: true, view_count: 120)
    end

    it 'ranks by the views the page shows, not by a column' do
      expect(query.scope.map(&:article_id).first(3))
        .to eq([inherited.id, historical.id, recent.id])
    end

    context 'ascending' do
      let(:sort_direction) { 'asc' }

      it 'ranks the fewest views first' do
        expect(query.scope.map(&:article_id).last(3))
          .to eq([recent.id, historical.id, inherited.id])
      end
    end
  end

  context 'with a direction that is not asc or desc' do
    let(:sort_column) { 'title' }
    let(:sort_direction) { 'sideways' }

    it 'keeps the default order' do
      expect(query.scope.map(&:article_id)).to eq([kept.id, deleted.id])
    end
  end

  it 'defers only the id to the ranking subquery, not every articles column' do
    sql = query.scope.to_sql
    expect(sql).to include('INNER JOIN (SELECT `articles_courses`.`id` FROM `articles_courses`')
    expect(sql).not_to include('`articles`.`title` AS')
  end

  describe 'filters' do
    let(:other_course) { create(:course, school: 'Other University', slug: 'Other/Course_(2025)') }
    let(:courses) { Course.where(id: [course.id, other_course.id]) }
    let(:filter_params) { {} }
    let(:filtered_query) do
      described_class.new(
        courses:, per_page: 25, offset: 0, too_many: false, **filter_params
      )
    end

    describe 'article_title' do
      let(:percent_article) { create(:article, title: '100% Pure') }
      let(:dollars_article) { create(:article, title: '100 dollars') }
      let(:underscore_article) { create(:article, title: 'P_zza') }
      let(:pizza_article) { create(:article, title: 'Pizza') }

      before do
        [percent_article, dollars_article, underscore_article, pizza_article].each do |article|
          create(:articles_course, course:, article:, tracked: true)
        end
      end

      it 'matches substrings of article titles' do
        result = described_class.new(
          courses:, per_page: 25, offset: 0, too_many: false, article_title: 'Kep'
        )
        expect(result.scope.map(&:article_id)).to eq([kept.id])
      end

      it 'escapes % wildcards in article_title' do
        result = described_class.new(
          courses:, per_page: 25, offset: 0, too_many: false, article_title: '100%'
        )
        expect(result.scope.map(&:article_id)).to eq([percent_article.id])
      end

      it 'escapes _ wildcards in article_title' do
        result = described_class.new(
          courses:, per_page: 25, offset: 0, too_many: false, article_title: 'P_zza'
        )
        expect(result.scope.map(&:article_id)).to eq([underscore_article.id])
      end
    end

    describe 'school' do
      let(:other_article) { create(:article, title: 'OtherSchoolArticle') }

      before do
        create(:articles_course, course: other_course, article: other_article, tracked: true)
      end

      it 'filters by selected schools and ignores blank entries' do
        result = described_class.new(
          courses:, per_page: 25, offset: 0, too_many: false, school: ['Other University', '']
        )
        expect(result.scope.map(&:article_id)).to eq([other_article.id])
      end
    end

    describe 'character_sum range' do
      it 'filters by char_added_from and char_added_to' do
        result = described_class.new(
          courses:, per_page: 25, offset: 0, too_many: false,
          char_added_from: '200', char_added_to: '600'
        )
        expect(result.scope.map(&:article_id)).to eq([deleted.id])
      end
    end

    describe 'references_count range' do
      let(:many_refs) { create(:article, title: 'ManyRefs') }
      let(:few_refs) { create(:article, title: 'FewRefs') }

      before do
        create(:articles_course, course:, article: many_refs, tracked: true, references_count: 15)
        create(:articles_course, course:, article: few_refs, tracked: true, references_count: 3)
      end

      it 'filters by references_count_from and references_count_to' do
        result = described_class.new(
          courses:, per_page: 25, offset: 0, too_many: false,
          references_count_from: '5', references_count_to: '20'
        )
        expect(result.scope.map(&:article_id)).to eq([many_refs.id])
      end
    end

    describe 'views range' do
      let(:timeslice_article) { create(:article, title: 'TimesliceViews', average_views: 100.0) }
      let(:historical_article) { create(:article, title: 'HistoricalViews') }

      before do
        # 10 days * 100 views/day = 1000 computed views, even though view_count is 0
        create(:articles_course, course:, article: timeslice_article, tracked: true,
                                 first_revision: 10.days.ago, average_views: 100.0, view_count: 0)
        # No first_revision, falls back to stored view_count = 300
        create(:articles_course, course:, article: historical_article, tracked: true,
                                 view_count: 300)
      end

      it 'filters using computed views matching the views column' do
        result = described_class.new(
          courses:, per_page: 25, offset: 0, too_many: false,
          view_count_from: '500', view_count_to: '1500'
        )
        expect(result.scope.map(&:article_id)).to eq([timeslice_article.id])
      end

      it 'includes historical articles via stored view_count fallback' do
        result = described_class.new(
          courses:, per_page: 25, offset: 0, too_many: false,
          view_count_from: '200', view_count_to: '400'
        )
        expect(result.scope.map(&:article_id)).to eq([historical_article.id])
      end
    end

    describe '#total_count' do
      it 'returns the total matching rows regardless of pagination limit' do
        result = described_class.new(
          courses:, per_page: 1, offset: 0, too_many: false, char_added_from: '50'
        )
        expect(result.scope.to_a.size).to eq(1)
        expect(result.total_count).to eq(2)
      end
    end
  end
end
