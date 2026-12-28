# frozen_string_literal: true

# Run with bundle exec rails runner docs/analytics_scripts/fact_verification_results/rounds.rb
require_dependency "#{Rails.root}/lib/analytics/fact_verification_report"

module FactVerificationResults
  module_function

  def rate(count, total)
    return '—' if total.zero?
    format('%d/%d (%.1f%%)', count, total, 100.0 * count / total)
  end

  def tally(counts)
    counts.map { |key, count| "#{key} = #{count}" }.join(', ').presence || '—'
  end

  def show_counts(row)
    puts "  First check correct  #{rate(row[:first_correct], row[:checked])}"
    puts "  Eventually correct   #{rate(row[:eventual_correct], row[:checked])}"
    puts "  Completed            #{rate(row[:completed], row[:participants])}"
    puts "  Disagreements        #{row[:disagreed]}"
    puts "  Unfinished           #{row[:open]}"
    show_attempts(row)
  end

  def show_attempts(row)
    puts "  Verdict checks       #{row[:attempts]}"
    puts "  Skipped claims       #{row[:skipped]}"
    puts "  Latest source access #{tally(row[:source_access])}"
    puts "  Consecutive checks on the same claim  #{tally(row[:transitions])}"
  end

  def show_round(round)
    puts "\nRound #{round[:number]} (#{round[:key]})"
    show_counts(round)
    puts "  Correct on a retry   #{round[:correct_on_retry]}"
    puts "  Correct on a new claim after another check  #{round[:correct_on_new_claim]}"
    if round.key?(:no_next_response)
      puts "  Finished with no response in the next round  #{round[:no_next_response]}"
    end
    puts "  Unmatched responses  #{round[:unmatched_responses]}"
    round[:claims].each do |claim|
      puts "\n#{claim[:label]}"
      show_counts(claim)
      puts "  First verdicts       #{tally(claim[:first_verdicts])}"
    end
  end

  def show(report)
    puts "All rounds completed   #{rate(report[:completed], report[:participants])}"
    puts 'Participation requires a saved response. Accuracy requires a checked verdict.'
    report[:rounds].each { |round| show_round(round) }
    puts "\nExcluded responses with unknown round  #{report[:unknown_round_responses]}"
    legacy = report[:legacy]
    puts "Pre-round responses  #{legacy[:responses]} " \
         "from #{legacy[:participants]} student-course pairs"
    puts "  Verdicts             #{tally(legacy[:verdicts])}"
    puts "  Source access        #{tally(legacy[:source_access])}"
  end
end

campaign = ENV['CAMPAIGN'].presence
begin
  report = FactVerificationReport.new(campaign:).generate
rescue ActiveRecord::RecordNotFound
  abort "No campaign with slug #{campaign}"
end
if ENV['FORMAT'] == 'json'
  puts JSON.pretty_generate(report)
else
  FactVerificationResults.show(report)
end
