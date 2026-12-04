# frozen_string_literal: true

require_dependency "#{Rails.root}/lib/wiki_api"

# Finds candidate edits for the detector comparison's short-text sample: a student's
# edits to English Wikipedia articles during a course and before ChatGPT's release, minus
# their own reverts, and the core comparison's pages and texts to leave out. Only the edit
# lists come from here; the sample builder fetches each edit's text.
class ShortEditCandidates
  # ChatGPT's release. Course dates and campaign names say which terms came before it; this
  # holds even if a course's dates were extended past it.
  CUTOFF = Time.utc(2022, 11, 30)
  # A student's own revert is not their writing.
  REVERT_TAGS = %w[mw-rollback mw-undo mw-manual-revert].freeze
  REVERT_COMMENT = /\b(?:revert(?:ed|ing)?|rv|rvv|undo|undid|AWB)\b/i
  CONTRIB_PROPS = 'ids|title|timestamp|comment|sizediff|tags'
  REVIDS_PER_QUERY = 50

  def initialize(wiki)
    @wiki = wiki
    @api = WikiApi.new(wiki)
  end

  # { user id => [[course id, campaign slug], ...] } for the students of this wiki's
  # courses in the given campaigns.
  def students(campaign_slugs)
    campaign_slugs.each_with_object(Hash.new { |hash, key| hash[key] = [] }) do |slug, students|
      CoursesUsers.joins(course: :campaigns)
                  .where(campaigns: { slug: }, courses: { home_wiki_id: @wiki.id },
                         role: CoursesUsers::Roles::STUDENT_ROLE)
                  .pluck(:user_id, :course_id)
                  .each { |user_id, course_id| students[user_id] << [course_id, slug] }
    end
  end

  # A student's edits across their courses, each with its course id and campaign slug,
  # once each. nil if any listing fails.
  def student_edits(username, courses)
    edits = courses.uniq(&:first).flat_map do |course_id, slug|
      listed = contributions(Course.find(course_id), username)
      return unless listed

      listed.map { |edit| edit.merge('course_id' => course_id, 'campaign_slug' => slug) }
    end
    edits.uniq { |edit| edit['revid'] }
  end

  # The student's article edits between the course's start and its end (or the cutoff),
  # newest first, as hashes with revid, parentid, pageid, title, timestamp, comment,
  # sizediff and tags. nil when the listing fails partway, so a student is never sampled
  # from a list missing their older edits.
  def contributions(course, username)
    edits = []
    continue = {}
    loop do
      response = @api.query(contribs_query(course, username).merge(continue))
      return unless response

      edits.concat(response.data['usercontribs'] || [])
      continue = response['continue']
      break unless continue
    end
    edits.reject { |edit| revert?(edit) || Time.zone.parse(edit['timestamp']) >= CUTOFF }
  end

  # Text hashes of the core comparison's texts.
  def core_text_shas
    @core_text_shas ||= ScoreDetectorComparisonCore.units.map(&:text_sha256).to_set
  end

  # Page ids of the revisions behind every unit holding a core text: the known-human texts
  # and the topic articles' versions. A short edit to one of these pages could be part of a
  # core text, so the short-text sample leaves the whole page out.
  def core_page_ids
    rev_ids = AiDetectionSample.where(text_sha256: core_text_shas.to_a).where.not(rev_id: nil)
                               .pluck(:rev_id, :from_rev_id).flatten.compact.reject(&:zero?).uniq
    rev_ids.each_slice(REVIDS_PER_QUERY).flat_map { |batch| page_ids_for(batch) }.to_set
  end

  private

  def contribs_query(course, username)
    { list: 'usercontribs', ucuser: username, ucnamespace: 0,
      ucstart: [course.end, CUTOFF].min.strftime('%Y%m%d%H%M%S'),
      ucend: course.start.strftime('%Y%m%d%H%M%S'),
      ucprop: CONTRIB_PROPS, uclimit: 'max' }
  end

  def revert?(edit)
    edit['tags'].to_a.intersect?(REVERT_TAGS) || edit['comment'].to_s.match?(REVERT_COMMENT)
  end

  def page_ids_for(rev_ids)
    response = @api.query(prop: 'info', revids: rev_ids.join('|'))
    raise "page lookup failed for revisions #{rev_ids.first}…" unless response

    response.data['pages'].to_h.keys.map(&:to_i).select(&:positive?)
  end
end
