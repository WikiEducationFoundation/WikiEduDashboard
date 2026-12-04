# frozen_string_literal: true

# Labels for the generic alert email, derived from alert type names and
# details keys so that screen readers get words instead of identifiers.
module AlertMailerHelper
  # 'AiSpikeAlert' => 'AI Spike Alert', 'DYKNominationAlert' => 'DYK Nomination Alert'
  def alert_type_name(type)
    words = type.gsub(/(?<=[a-z])(?=[A-Z])|(?<=[A-Z])(?=[A-Z][a-z])/, ' ')
    with_ai_acronym(words)
  end

  # :recent_alert_tally_by_type => 'Recent alert tally by type'
  def alert_detail_label(key)
    with_ai_acronym(key.to_s.humanize)
  end

  # False and 0 are worth showing; nil and empty values are not.
  def alert_detail_present?(value)
    return false if value.nil?
    !(value.respond_to?(:empty?) && value.empty?)
  end

  # Details keys that hold the id, or ids, of other alerts, like ai_edit_alert_ids
  def alert_id_key?(key)
    key.to_s.match?(/alert_ids?\z/)
  end

  def alert_page_url(alert_id)
    "https://#{ENV['dashboard_url']}/alerts_list/#{alert_id}"
  end

  private

  def with_ai_acronym(text)
    text.gsub(/\bAi\b/, 'AI')
  end
end
