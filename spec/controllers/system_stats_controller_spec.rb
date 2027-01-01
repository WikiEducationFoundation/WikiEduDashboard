# frozen_string_literal: true

require 'rails_helper'

describe SystemStatsController, type: :request do
  let(:admin) { create(:admin) }
  let(:user) { create(:user) }

  describe '#index' do
    context 'when user is not signed in' do
      it 'redirects or returns 401/302' do
        get '/system_stats'
        expect(response.status).to eq(302).or eq(401)
      end
    end

    context 'when user is not an admin' do
      before do
        allow_any_instance_of(ApplicationController).to receive(:current_user).and_return(user)
      end

      it 'returns 302 or 401' do
        get '/system_stats'
        expect(response.status).to eq(302).or eq(401)
      end
    end

    context 'when user is an admin' do
      before do
        allow_any_instance_of(ApplicationController).to receive(:current_user).and_return(admin)
      end

      it 'renders 200 for HTML format' do
        get '/system_stats'
        expect(response.status).to eq(200)
      end

      it 'returns JSON with expected structure' do
        create(:system_stat, snapshot_date: Time.zone.today)

        get '/system_stats.json'
        expect(response.status).to eq(200)
        expect(response.content_type).to include('application/json')

        json = JSON.parse(response.body)
        expect(json).to have_key('kpis')
        expect(json).to have_key('trends')
      end
    end
  end

  describe '#wiki_trends' do
    context 'when user is not signed in' do
      it 'redirects or returns 401/302' do
        get '/system_stats/wiki_trends.json'
        expect(response.status).to eq(302).or eq(401)
      end
    end

    context 'when user is not an admin' do
      before do
        allow_any_instance_of(ApplicationController).to receive(:current_user).and_return(user)
      end

      it 'returns 302 or 401' do
        get '/system_stats/wiki_trends.json'
        expect(response.status).to eq(302).or eq(401)
      end
    end

    context 'when user is an admin' do
      before do
        allow_any_instance_of(ApplicationController).to receive(:current_user).and_return(admin)
      end

      it 'returns JSON with expected structure' do
        wiki_stats = {
          'en.wikipedia.org' => {
            'edits' => 10, 'programs' => 1, 'tracked_programs' => 2, 'articles_created' => 2,
            'new_editors_with_preregistration' => 3, 'retained_editors' => 1
          }
        }
        create(:system_stat, snapshot_date: Time.zone.today, wiki_stats: wiki_stats)

        get '/system_stats/wiki_trends.json'
        expect(response.status).to eq(200)
        expect(response.content_type).to include('application/json')

        json = JSON.parse(response.body)
        expect(json).to have_key('months')
        expect(json).to have_key('wiki_trends')
        expect(json).to have_key('wiki_stats')
        expect(json['wiki_trends']['en.wikipedia.org']).to have_key('retained_editors')
        expect(json['wiki_stats'].first).to have_key('retained_editors')
        expect(json['wiki_stats'].first['tracked_programs']).to eq(2)
      end

      context 'when monthly snapshots credit edits to different wikis' do
        let(:old_rules) do
          { 'en.wikipedia.org' => { 'edits' => 800, 'programs' => 1, 'articles_created' => 1 } }
        end
        let(:new_rules) do
          { 'en.wikipedia.org' => { 'edits' => 700, 'programs' => 1, 'tracked_programs' => 1,
                                    'articles_created' => 0 },
            'www.wikidata.org' => { 'edits' => 100, 'programs' => 0, 'tracked_programs' => 1,
                                    'articles_created' => 1 } }
        end

        def wiki_trends
          get '/system_stats/wiki_trends.json'
          JSON.parse(response.body)['wiki_trends']
        end

        it 'leaves out the edit and article changes across the switch to per-wiki rules' do
          create(:system_stat, snapshot_date: 1.month.ago.end_of_month, wiki_stats: old_rules)
          create(:system_stat, snapshot_date: Time.zone.today, wiki_stats: new_rules)

          trends = wiki_trends
          expect(trends['www.wikidata.org']['edits']).to eq([nil])
          expect(trends['www.wikidata.org']['articles_created']).to eq([nil])
          expect(trends['en.wikipedia.org']['edits']).to eq([nil])
          expect(trends['www.wikidata.org']['programs']).to eq([0])
        end

        it 'reports the changes between two snapshots that use the per-wiki rules' do
          create(:system_stat, snapshot_date: 1.month.ago.end_of_month, wiki_stats: new_rules)
          newer = new_rules.deep_dup
          newer['www.wikidata.org']['edits'] = 130
          create(:system_stat, snapshot_date: Time.zone.today, wiki_stats: newer)

          trends = wiki_trends
          expect(trends['www.wikidata.org']['edits']).to eq([30])
          expect(trends['www.wikidata.org']['articles_created']).to eq([0])
        end
      end
    end
  end

  describe '#facilitators' do
    context 'when user is not signed in' do
      it 'redirects or returns 401/302' do
        get '/system_stats/facilitators.json'
        expect(response.status).to eq(302).or eq(401)
      end
    end

    context 'when user is not an admin' do
      before do
        allow_any_instance_of(ApplicationController).to receive(:current_user).and_return(user)
      end

      it 'returns 302 or 401' do
        get '/system_stats/facilitators.json'
        expect(response.status).to eq(302).or eq(401)
      end
    end

    context 'when user is an admin' do
      before do
        allow_any_instance_of(ApplicationController).to receive(:current_user).and_return(admin)
      end

      it 'returns JSON with expected structure' do
        f_user = create(:user, username: 'test_facilitator')
        create(:facilitator_stat, user: f_user, total_edits: 1000)

        get '/system_stats/facilitators.json'
        expect(response.status).to eq(200)
        expect(response.content_type).to include('application/json')

        json = JSON.parse(response.body)
        expect(json).to have_key('facilitators')
        expect(json['facilitators'].length).to eq(1)

        first_facilitator = json['facilitators'].first
        expect(first_facilitator['username']).to eq('test_facilitator')
        expect(first_facilitator['edits']).to eq(1000)
        expect(first_facilitator['courses']).to eq(3)
        expect(first_facilitator['activeCourses']).to eq(1)
        expect(first_facilitator['students']).to eq(45)
        expect(first_facilitator['newEditors']).to eq(25)
        expect(first_facilitator['retainedNewEditors']).to eq(0)
        expect(first_facilitator['activeInYear']).to eq(true)
      end

      it 'calculates monthly activity deltas correctly' do
        create(:system_stat, snapshot_date: 2.months.ago.end_of_month.to_date, total_edits: 100)
        create(:system_stat, snapshot_date: 1.month.ago.end_of_month.to_date, total_edits: 300)

        get '/system_stats.json'
        json = JSON.parse(response.body)
        expect(json['trends']).to be_an(Array)
        # Delta for 1.month.ago should be 300 - 100 = 200
        latest_trend = json['trends'].last
        expect(latest_trend['edits']).to eq(200)
      end
    end
  end
end
