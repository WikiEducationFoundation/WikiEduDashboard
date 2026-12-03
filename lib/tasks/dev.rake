# frozen_string_literal: true

require "#{Rails.root}/setup/populate_dashboard"
require "#{Rails.root}/setup/populate_surveys"
require "#{Rails.root}/lib/scrub_personal_data"

namespace :dev do
  desc 'Set up some example data'
  task populate: :environment do
    populate_dashboard
  end

  desc 'Copy a course from production'
  task copy_course: :environment do
    ARGV.each { |a| task(a.to_sym) {} }

    course_url = ARGV[1]
    make_copy_of course_url
  end
  desc 'Remove personal data and credentials from a development copy of production'
  task scrub_personal_data: :environment do
    database = ActiveRecord::Base.connection.current_database
    puts "Scrubbing personal data in #{database} (see config/personal_data_columns.yml)"
    ScrubPersonalData.new.counts.each { |column, rows| puts "#{column}: #{rows} rows" }
  end

  desc 'Populate Survey Questions'
  task populate_surveys: :environment do
    mode = ENV['mode']
    case mode
    when 'clear'
      clear_all
    else
      populate_all
    end
  end
end
