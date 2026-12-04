# frozen_string_literal: true

# One row per tracked background process (a scheduled job, one step of the
# constant update, inbound email), recording how its most recent run ended and,
# while it keeps failing, when the failures began. Read by the admin process
# health page; see ProcessHealthCheck and ProcessHealthRegistry.
class CreateProcessHealthChecks < ActiveRecord::Migration[8.1]
  def change
    create_table :process_health_checks,
                 charset: 'utf8mb4', collation: 'utf8mb4_unicode_ci' do |t|
      t.string :key, null: false
      t.string :last_outcome
      t.datetime :last_run_at
      t.datetime :last_succeeded_at
      t.datetime :last_failed_at
      t.datetime :failing_since
      t.integer :consecutive_failures, null: false, default: 0
      t.text :last_error
      t.timestamps
    end
    add_index :process_health_checks, :key, unique: true
  end
end
