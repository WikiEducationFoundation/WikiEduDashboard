# frozen_string_literal: true

class AddAddressedToAssignmentSuggestions < ActiveRecord::Migration[8.1]
  def change
    add_column :assignment_suggestions, :addressed, :boolean, default: false, null: false
  end
end
