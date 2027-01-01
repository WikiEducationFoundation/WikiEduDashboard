# frozen_string_literal: true

require 'rails_helper'
require_dependency "#{Rails.root}/lib/analytics/fact_verification_report"

describe FactVerificationReport do
  let(:course) { create(:course) }
  let(:student) { create(:user, username: 'PrivateStudent') }
  let(:wiki) { Wiki.get_or_create(language: 'en', project: 'wikipedia') }
  let(:first) { claim(1) }
  let(:alternative) { claim(2) }
  let(:second) { claim(3) }
  let(:third) { claim(4) }
  let(:report) { described_class.new.generate }
  let(:round) { report[:rounds].first }

  def claim(number)
    VerificationClaim.create!(wiki:, mw_rev_id: number, sentence: "Sentence #{number}",
                              article_title: "Article_#{number}")
  end

  def respond_to_claim(item, *verdicts, user: student, in_course: course, **options)
    answers = { 'source_access' => 'accessed', 'verdict' => verdicts.last }
    key = ClaimVerification::Rounds.new.round_for(item)&.key
    record = VerificationClaimResponse.new(user:, course: in_course, verification_claim: item,
                                           round: key, answers:, **options)
    verdicts.each { |verdict| record.record_attempt(verdict) }
    record.save!
    record
  end

  before { verification_rounds([first, alternative], [second], [third]) }

  it 'counts one round per student and course, including a retry on another claim' do
    respond_to_claim(first, 'partial_support')
    respond_to_claim(alternative, 'full_support', completed_at: Time.zone.now)
    VerificationClaimAssignment.create!(user: student, course:, verification_claim: alternative)
    expect(round).to include(participants: 1, checked: 1, first_correct: 0, eventual_correct: 1,
                             completed: 1, open: 0, skipped: 1)
    expect(round).to include(correct_on_retry: 0, correct_on_new_claim: 1)
    expect(round[:claims].first).to include(checked: 1, eventual_correct: 0, skipped: 1)
    expect(round[:claims].last).to include(first_correct: 1, skipped: 0)
    expect(round[:transitions]).to be_empty
  end

  it 'keeps repeated checks in order without counting a retry as a new participant' do
    respond_to_claim(first, 'unsupported', 'unsupported', 'undetermined', 'full_support',
                     completed_at: Time.zone.now)
    expect(round).to include(checked: 1, first_correct: 0, eventual_correct: 1, attempts: 4)
    expect(round).to include(correct_on_retry: 1, correct_on_new_claim: 0)
    expect(round[:transitions]).to eq('unsupported -> unsupported' => 1,
                                      'unsupported -> undetermined' => 1,
                                      'undetermined -> full_support' => 1)
  end

  it 'keeps verdict changes specific to the claim being checked' do
    respond_to_claim(first, 'partial_support', 'undetermined')
    respond_to_claim(alternative, 'unsupported', 'full_support', completed_at: Time.zone.now)
    expect(round[:claims].first[:transitions]).to eq('partial_support -> undetermined' => 1)
    expect(round[:claims].last[:transitions]).to eq('unsupported -> full_support' => 1)
    expect(round[:transitions].values.sum).to eq(2)
  end

  it 'shows first verdicts for each claim, excluding retries and source-only skips' do
    respond_to_claim(first, 'undetermined', 'full_support', completed_at: Time.zone.now)
    respond_to_claim(first, 'partial_support', user: create(:user))
    respond_to_claim(alternative, answers: { 'source_access' => 'inaccessible' })
    expect(round[:claims].first[:first_verdicts]).to eq('undetermined' => 1, 'partial_support' => 1)
    expect(round[:claims].last[:first_verdicts]).to be_empty
  end

  it 'counts a disagreement as completion without treating it as a correct verdict' do
    respond_to_claim(first, 'partial_support', completed_at: Time.zone.now,
                     answers: { 'verdict' => 'partial_support', 'source_access' => 'accessed',
                                'disagreement' => 'Private explanation' })
    expect(round).to include(completed: 1, disagreed: 1, eventual_correct: 0, open: 0)
    expect(report.to_json).not_to match(/Private|Sentence/)
  end

  it 'keeps source-only responses out of both accuracy denominators' do
    respond_to_claim(first, answers: { 'source_access' => 'inaccessible' })
    respond_to_claim(alternative, answers: { 'source_access' => 'nonexistent' })
    VerificationClaimAssignment.create!(user: student, course:, verification_claim: alternative)
    expect(round).to include(checked: 0, participants: 1, open: 1, skipped: 1)
    expect(round[:source_access]).to eq('inaccessible' => 1, 'nonexistent' => 1)
  end

  it 'keeps earlier attempts when a later source-access answer clears the verdict' do
    respond_to_claim(first, 'undetermined', answers: { 'source_access' => 'inaccessible' })
    VerificationClaimAssignment.create!(user: student, course:, verification_claim: first)
    expect(round).to include(checked: 1, open: 1, skipped: 0, attempts: 1, eventual_correct: 0)
  end

  it 'separates legacy responses and flags unknown round keys' do
    respond_to_claim(first, round: nil,
                     answers: { 'source_access' => 'accessed', 'verdict' => 'full_support' })
    respond_to_claim(second, 'full_support', round: 'retired')
    expect(report[:legacy]).to include(responses: 1, verdicts: { 'full_support' => 1 })
    expect(report[:unknown_round_responses]).to eq(1)
    expect(report[:participants]).to eq(0)
    expect(round[:checked]).to eq(0)
  end

  it 'scopes by campaign and counts the same student separately across courses' do
    other = create(:course, slug: 'Other/Subject_(Spring)')
    campaign = create(:campaign, title: 'Spring report')
    campaign.courses << course
    respond_to_claim(first, 'full_support', completed_at: Time.zone.now)
    respond_to_claim(first, 'partial_support', in_course: other)
    expect(round).to include(participants: 2, first_correct: 1, open: 1)
    scoped = described_class.new(campaign: campaign.slug).generate
    expect(scoped[:rounds].first).to include(participants: 1, checked: 1, open: 0)
  end

  it 'requires completion in all configured rounds for the same student and course' do
    respond_to_claim(first, 'full_support', completed_at: Time.zone.now)
    respond_to_claim(second, 'partial_support', completed_at: Time.zone.now)
    respond_to_claim(third, 'unsupported', completed_at: Time.zone.now)
    respond_to_claim(first, 'partial_support', user: create(:user, username: 'AnotherStudent'))
    expect(report).to include(participants: 2, completed: 1)
    expect(report[:rounds].map { |row| row[:completed] }).to eq([1, 1, 1])
  end

  it 'distinguishes a pause between rounds from an unfinished response in the next round' do
    other = create(:course, slug: 'Other/Subject_(Spring)')
    respond_to_claim(first, 'full_support', completed_at: Time.zone.now)
    respond_to_claim(first, 'full_support', in_course: other, completed_at: Time.zone.now)
    respond_to_claim(second, answers: { 'source_access' => 'inaccessible' })
    expect(round).to include(completed: 2, open: 0, no_next_response: 1)
    expect(report[:rounds].second).to include(open: 1, no_next_response: 0)
    expect(report[:rounds].last).not_to have_key(:no_next_response)
  end

  it 'tracks progression after a disagreement without inflating accuracy' do
    respond_to_claim(first, 'partial_support', completed_at: Time.zone.now,
                     answers: { 'verdict' => 'partial_support', 'source_access' => 'accessed',
                                'disagreement' => 'I read the source differently.' })
    expect(round).to include(disagreed: 1, eventual_correct: 0, no_next_response: 1)
    respond_to_claim(second, 'partial_support', completed_at: Time.zone.now)
    expect(described_class.new.generate[:rounds].first[:no_next_response]).to eq(0)
  end

  it 'does not create the configured claims just to report on an empty campaign' do
    real_verification_rounds
    expect { report }.not_to change(VerificationClaim, :count)
    expect(report).to include(participants: 0, completed: 0)
    expect(report[:rounds].size).to eq(3)
  end

  it 'treats a switch before the first check as a first try' do
    respond_to_claim(first, answers: { 'source_access' => 'inaccessible' })
    respond_to_claim(alternative, 'full_support', completed_at: Time.zone.now)
    expect(round).to include(first_correct: 1, correct_on_new_claim: 0, checked: 1)
  end

  it 'still counts a finished round when its claim has since been replaced' do
    respond_to_claim(first, 'full_support', completed_at: Time.zone.now)
    verification_rounds([alternative], [second], [third])
    expect(round).to include(completed: 1, unmatched_responses: 1)
    expect(round[:claims].first[:participants]).to eq(0)
  end

  it 'reports the new selection when a student returns to a skipped claim' do
    respond_to_claim(first, 'partial_support')
    selection = VerificationClaimAssignment.create!(user: student, course:,
                                                     verification_claim: alternative)
    analytics = described_class.new
    expect(analytics.generate[:rounds].first[:skipped]).to eq(1)
    selection.update!(verification_claim: first)
    expect(analytics.generate[:rounds].first[:skipped]).to eq(0)
  end

  it 'rejects an unknown campaign instead of reporting all courses' do
    expect { described_class.new(campaign: 'missing') }.to raise_error(ActiveRecord::RecordNotFound)
  end
end
