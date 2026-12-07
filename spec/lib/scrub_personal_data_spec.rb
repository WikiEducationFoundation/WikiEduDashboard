# frozen_string_literal: true

require 'rails_helper'
require "#{Rails.root}/lib/scrub_personal_data"

describe ScrubPersonalData do
  describe 'config/personal_data_columns.yml' do
    let(:classification) { described_class.classification }
    let(:classified) do
      scrubbed = classification['scrub'].flat_map { |t, cols| cols.keys.map { |c| "#{t}.#{c}" } }
      kept = classification['keep'].flat_map { |t, cols| cols.map { |c| "#{t}.#{c}" } }
      scrubbed + kept
    end
    let(:text_columns) do
      connection = ActiveRecord::Base.connection
      tables = connection.tables - %w[schema_migrations ar_internal_metadata]
      tables.flat_map do |table|
        connection.columns(table).select { |c| %i[string text json binary].include?(c.type) }
                  .map { |c| "#{table}.#{c.name}" }
      end
    end

    it 'classifies every text-like column in the database as scrubbed or kept' do
      expect(text_columns - classified).to be_empty
    end

    it 'names only columns that exist, each once' do
      expect(classified - text_columns).to be_empty
      expect(classified.tally.select { |_, n| n > 1 }).to be_empty
    end
  end

  describe '.new' do
    let(:user) do
      create(:user, email: 'student@school.edu', real_name: 'Real Name',
                    wiki_token: 'token', wiki_secret: 'secret', chat_password: 'pw')
    end
    let(:course) { create(:course) }
    let!(:courses_user) do
      create(:courses_user, user:, course:, real_name: 'Real Name', assigned_article_title: 'Ant')
    end
    let!(:alert) do
      create(:alert, user:, course:, message: 'Please help me',
                     details: { sender_email: 'student@school.edu', title: 'Ant' })
    end
    let!(:salesforce_setting) { Setting.create(key: 'salesforce', value: { token: 'abc' }) }
    let!(:other_setting) { Setting.create(key: 'site_notice', value: { message: 'Hi' }) }

    it 'scrubs personal data and credentials and keeps public data' do
      described_class.new

      expect(user.reload).to have_attributes(
        email: "users-#{user.id}@example.test", real_name: nil, wiki_token: nil,
        wiki_secret: nil, chat_password: nil
      )
      expect(courses_user.reload).to have_attributes(real_name: nil, assigned_article_title: 'Ant')
      expect(alert.reload.message).to be_nil
      expect(alert.details).to eq(sender_email: 'redacted@example.test', title: 'Ant')
      expect(salesforce_setting.reload.value).to eq({})
      expect(other_setting.reload.value).to eq(message: 'Hi')
    end

    it 'removes the subject and cc names that inbound email stores in ticket details' do
      TicketDispenser::Dispenser.call(
        content: 'My grade', owner_id: user.id, sender_id: user.id,
        details: { subject: 'About my grade', sender_email: 'student@school.edu',
                   cc: [{ email: 'parent@home.net', name: 'Parent Name' }] }
      )
      described_class.new

      message = TicketDispenser::Message.last
      expect(message).to have_attributes(content: 'scrubbed', details: {})
    end

    it 'changes nothing when run a second time' do
      described_class.new
      expect(described_class.new.counts.values).to all(eq(0))
    end

    it 'refuses to run outside development and test' do
      allow(Rails).to receive(:env).and_return(ActiveSupport::EnvironmentInquirer.new('production'))
      expect { described_class.new }.to raise_error(described_class::NotDevelopmentError)
    end
  end
end
