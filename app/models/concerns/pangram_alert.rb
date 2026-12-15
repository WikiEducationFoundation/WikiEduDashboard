# frozen_string_literal: true

# Shared evidence and page classification. Only AiEditAlert participates in
# student follow-up, instructor advice and course AI statistics.
module PangramAlert
  # Workers can finish out of order. A later edit must not silence the first one.
  def self.earlier_page_alert(course_id, article_id, revision_id)
    Alert.pangram_alerts.where(course_id:, article_id:)
         .where('revision_id < ?', revision_id).order(revision_id: :desc).select(:id, :type).first
  end

  def wiki
    article&.wiki || Wiki.default_wiki
  end

  def url
    "#{wiki.base_url}/w/index.php?diff=#{revision_id}"
  end

  def page_url
    article&.url || url
  end

  def pangram_url
    details[:pangram_share_link]
  end

  def pangram_headline
    details[:headline_result]
  end

  def pangram_prediction
    details[:pangram_prediction]
  end

  def average_ai_likelihood
    details[:average_ai_likelihood]
  end

  def fraction_ai_generated
    details[:fraction_ai_content]
  end

  def fraction_ai_assisted
    details[:fraction_mixed_content]
  end

  def max_ai_likelihood
    details[:max_ai_likelihood]
  end

  def predicted_ai_window_count
    details[:predicted_ai_window_count]
  end

  def predicted_llm
    details[:predicted_llm]
  end

  def article_title
    details[:article_title]
  end

  def prior_alert_id_for_page
    details[:prior_alert_for_page]
  end

  def mainspace?
    page_type == :mainspace
  end

  def non_exercise_sandbox?
    page_type == :sandbox
  end

  def page_type # rubocop:disable Metrics/MethodLength,Metrics/CyclomaticComplexity
    case article_title
    when /Choose an Article/
      :choose_an_article
    when /Evaluate an Article/
      :evaluate_an_article
    when %r{/Bibliography}
      :bibliography
    when %r{/Outline}
      :outline
    when /Peer Review/
      :peer_review
    when /^User:/ # catchall for other sandboxes
      :sandbox
    when /^Draft:/
      :draft
    when /^Talk:/
      :talk_page
    when /^User talk:/
      :user_talk
    when /^Template talk:/
      :template_talk
    else
      namespaced_title? ? :unknown : :mainspace
    end
  end

  # Namespace names and aliases on English Wikipedia, the only wiki that gets
  # AI alerts. A title that contains a colon is in mainspace unless the text
  # before the first colon is one of these, e.g. "Star Wars: A New Hope".
  EN_WIKI_NAMESPACES = [
    'Talk', 'User', 'User talk', 'Wikipedia', 'Wikipedia talk', 'WP', 'WT',
    'Project', 'Project talk', 'File', 'File talk', 'Image', 'Image talk',
    'MediaWiki', 'MediaWiki talk', 'Template', 'Template talk', 'Help', 'Help talk',
    'Category', 'Category talk', 'Portal', 'Portal talk', 'Draft', 'Draft talk',
    'TimedText', 'TimedText talk', 'Module', 'Module talk', 'Event', 'Event talk',
    'Special', 'Media'
  ].to_set.freeze

  def namespaced_title?
    return false unless article_title&.include?(':')

    EN_WIKI_NAMESPACES.include?(article_title.split(':', 2).first.tr('_', ' ').strip)
  end
end
