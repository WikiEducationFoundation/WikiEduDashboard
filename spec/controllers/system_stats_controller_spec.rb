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
