# frozen_string_literal: true

require_dependency "#{Rails.root}/lib/wiki_api"

# Reconcile shared links after an editor joins or leaves. Check the wiki outside
# the assignment save transaction. This only changes links, never wiki content.
class ReassignSandbox
  def initialize(assignment)
    @assignment = assignment
    @others = assignment.other_article_assignments
    return if @others.empty?

    if assignment.destroyed? || !assignment.user_id
      editor_left
    elsif @others.all?(&:reviewing?) && assignment.sandbox_url == assignment.default_sandbox_url
      first_editor_joined
    end
  end

  private

  def editor_left
    old_url = departing_url
    return if old_url.blank?
    group = @others.select { |other| other.sandbox_url == old_url }
    return if group.empty? || !owned_default?(old_url)

    successor = group.find(&:editing?)
    if successor && unused?(group)
      relink(group, successor.default_sandbox_url)
    else
      # Remember where the shared link came from, even if the co-editors
      # leave later. A reviewer may also have a manually selected link.
      update_group(group) { |member| member.flags[:former_editor_sandbox] = old_url }
    end
  end

  def departing_url
    return @assignment.sandbox_url if @assignment.destroyed?
    @assignment.sandbox_url_before_last_save
  end

  def owned_default?(url)
    owner = if @assignment.destroyed?
              @assignment.user
            else
              User.find_by(id: @assignment.user_id_before_last_save)
            end
    owner && url == @assignment.default_sandbox_url(owner.username)
  end

  def first_editor_joined
    groups = @others.group_by(&:sandbox_url)
    old_url = groups.keys.find do |url|
      url.present? && groups[url].any? { |review| review.flags[:former_editor_sandbox] == url }
    end
    inherit_or_replace(groups.delete(old_url), old_url) if old_url

    # A reviewer who arrived before any editor has a temporary default.
    groups.each do |url, reviews|
      next if url == @assignment.sandbox_url
      next unless reviews.any? { |review| review.default_sandbox_url == url }
      relink(reviews, @assignment.sandbox_url) if unused?(reviews)
    end
  end

  def inherit_or_replace(reviews, old_url)
    return if old_url == @assignment.sandbox_url
    if unused?(reviews)
      relink(reviews, @assignment.sandbox_url)
    else
      update_group([@assignment]) do |editor|
        editor.sandbox_url = old_url
        editor.flags[:former_editor_sandbox] = old_url
      end
      @assignment.reload
    end
  end

  def relink(group, new_url)
    update_group(group) do |member|
      member.flags.delete(:former_editor_sandbox)
      member.sandbox_url = new_url
    end
  end

  def update_group(group)
    # Never overwrite a link changed while we waited for the wiki.
    previous = group.index_by(&:id)
    Assignment.transaction do
      Assignment.where(id: previous.keys).order(:id).lock.each do |member|
        original = previous.fetch(member.id)
        next unless member.user_id == original.user_id && member.sandbox_url == original.sandbox_url
        yield member
        member.save!
      end
    end
  end

  def unused?(group)
    titles = CheckAssignmentStatus.collect_sandboxes(group).pluck(:pagename).uniq
    api = WikiApi.new(group.first.wiki)
    titles.each_slice(50).all? { |batch| all_missing?(api.get_page_info(batch), batch) }
  end

  # A blank page can have revisions. Only an explicit missing result for
  # every page is sufficient, including when the API is unavailable.
  def all_missing?(info, titles)
    pages = info['pages'] if info.is_a?(Hash)
    return false unless pages.is_a?(Hash) && pages.size == titles.size
    missing = pages.values.filter_map do |page|
      next unless page.is_a?(Hash) && page['missing'] && !page.key?('invalid')
      page['title'].tr(' ', '_') if page['title'].is_a?(String)
    end
    titles_missing?(titles, missing, info['normalized'])
  end

  # MediaWiki may localize the User: namespace in its response.
  def titles_missing?(titles, missing, mappings)
    normalized = Array(mappings).grep(Hash).index_by { |entry| entry['from'] }
    titles.all? do |title|
      canonical = normalized.dig(title, 'to') || title
      canonical.is_a?(String) && missing.include?(canonical.tr(' ', '_'))
    end
  end
end
