# frozen_string_literal: true

# Overwrites non-public personal data and credentials in a development copy of
# the production database, so the copy can be worked on — including by AI
# coding agents — without exposing them. Which columns are scrubbed, and how,
# is set in config/personal_data_columns.yml.
#
# It never reads values into Ruby except for the 'salesforce' setting, and
# reports only the number of rows changed per column.
#
#   bin/rails dev:scrub_personal_data
class ScrubPersonalData
  COLUMNS_FILE = Rails.root.join('config', 'personal_data_columns.yml')
  STRATEGIES = %w[nullify fake_email placeholder unique_placeholder redact_emails
                  salesforce_credentials].freeze
  EMAIL_PATTERN = '\\b(?!redacted@example\\.test)[A-Za-z0-9._%+-]+@[A-Za-z0-9-]+(\\.[A-Za-z0-9-]+)+'
  REDACTED_EMAIL = 'redacted@example.test'
  PLACEHOLDER = 'scrubbed'

  class NotDevelopmentError < StandardError; end

  # { 'scrub' => { table => { column => strategy } }, 'keep' => { table => [columns] } }
  def self.classification
    YAML.load_file(COLUMNS_FILE)
  end

  # { 'table.column' => rows changed }
  attr_reader :counts

  def initialize
    unless Rails.env.development? || Rails.env.test?
      raise NotDevelopmentError, "refusing to scrub the #{Rails.env} database"
    end
    @counts = {}
    perform
  end

  private

  def perform
    self.class.classification['scrub'].each do |table, columns|
      columns.each do |column, strategy|
        raise ArgumentError, "unknown strategy #{strategy}" unless STRATEGIES.include?(strategy)
        @counts["#{table}.#{column}"] = send(strategy, quote_table(table), quote_column(column))
      end
    end
  end

  def nullify(table, column)
    update "UPDATE #{table} SET #{column} = NULL WHERE #{column} IS NOT NULL"
  end

  def fake_email(table, column)
    prefix = connection.quote("#{table.delete('`')}-")
    update <<~SQL.squish
      UPDATE #{table} SET #{column} = CONCAT(#{prefix}, id, '@example.test')
      WHERE #{column} IS NOT NULL AND #{column} <> ''
      AND #{column} <> CONCAT(#{prefix}, id, '@example.test')
    SQL
  end

  def placeholder(table, column)
    value = connection.quote(PLACEHOLDER)
    update "UPDATE #{table} SET #{column} = #{value} WHERE #{column} <> #{value}"
  end

  def unique_placeholder(table, column)
    value = "CONCAT(#{connection.quote("#{PLACEHOLDER}-")}, id)"
    update "UPDATE #{table} SET #{column} = #{value} WHERE #{column} <> #{value}"
  end

  def redact_emails(table, column)
    pattern = connection.quote(EMAIL_PATTERN)
    update <<~SQL.squish
      UPDATE #{table}
      SET #{column} = REGEXP_REPLACE(#{column}, #{pattern}, #{connection.quote(REDACTED_EMAIL)})
      WHERE #{column} REGEXP #{pattern}
    SQL
  end

  def salesforce_credentials(_table, _column)
    settings = Setting.where(key: 'salesforce').select { |setting| setting.value.present? }
    settings.each { |setting| setting.update!(value: {}) }
    settings.size
  end

  def update(sql)
    connection.exec_update(sql)
  end

  def quote_table(name)
    connection.quote_table_name(name)
  end

  def quote_column(name)
    connection.quote_column_name(name)
  end

  def connection
    ActiveRecord::Base.connection
  end
end
