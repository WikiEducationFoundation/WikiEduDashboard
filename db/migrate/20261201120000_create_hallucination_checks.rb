# frozen_string_literal: true

# A GPTZero hallucination check requested from the admin AI tools page: the
# document sent (article prose with its in-text citation markers and
# reference list, or pasted text) and GPTZero's result, run in the background.
class CreateHallucinationChecks < ActiveRecord::Migration[8.1]
  def change
    create_table :hallucination_checks do |t|
      t.integer :wiki_id
      t.integer :mw_rev_id
      t.string :url, limit: 1000
      t.integer :requester_id
      t.string :status, null: false, default: 'queued'
      t.text :document, size: :medium, null: false
      t.integer :word_count
      t.integer :reference_count
      t.text :result, size: :medium
      t.text :error
      t.datetime :started_at
      t.datetime :completed_at
      t.timestamps
    end
  end
end
