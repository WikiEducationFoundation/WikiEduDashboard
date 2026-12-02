# frozen_string_literal: true

require_dependency "#{Rails.root}/lib/ai/prose_sentences"
require_dependency "#{Rails.root}/lib/ai/short_edit_candidates"
require_dependency "#{Rails.root}/lib/ai/diff_edit_summary"
require_dependency "#{Rails.root}/lib/ai/packed_ids"

# The human half of the detector comparison's short-text sample: single English Wikipedia
# article edits by students in pre-ChatGPT Wiki Ed courses, from one sentence to MAX_WORDS
# words, filling a quota for each length band and edit type. Each unit is exactly the text
# the Dashboard extracts from the edit (GetRevisionPlaintext in diff mode), so the sample
# goes below production alerting's 500-character floor.
#
# Students are taken once each, in a random order fixed by the seed, with the article edits
# from all their pre-ChatGPT courses in their own seeded random order. An edit is kept when
# it passes the rules in #rejection and its band and type still need texts. The README's
# "Short texts" section explains the rules. A run stops when every quota is met or after
# max_fetches edit texts. Running it again continues: the sample's units restore the
# counts, and a Setting remembers which students were visited.
#
#   builder = BuildAiDetectionSampleFromShortStudentEdits.new(
#     sample_name: 'short_student_edits_2026_12', terms: %w[spring_2021 fall_2021])
#   builder.report
class BuildAiDetectionSampleFromShortStudentEdits < BuildAiDetectionSample
  BANDS = { '1' => 1..1, '2-3' => 2..3, '4-6' => 4..6, '7-12' => 7..12, '13+' => 13.. }.freeze
  EDIT_TYPES = %w[addition edit].freeze
  MAX_WORDS = 300
  # An edit of existing text brings its whole paragraph along. Below this share of the
  # paragraph's prose written by the edit itself, it's a copyedit of others' text.
  MIN_CHANGED_FRACTION = 0.15
  PER_STUDENT = 2
  FETCHES_PER_STUDENT = 10
  SEED = 20261201

  def initialize(sample_name:, terms:, per_band: 200, max_fetches: 10_000, seed: SEED,
                 verbose: false)
    super(sample_name:, verbose:, min_text_length: 1)
    @quota = per_band / EDIT_TYPES.size
    @max_fetches = max_fetches
    @seed = seed
    @stats = Hash.new(0)
    @finder = ShortEditCandidates.new(enwiki)
    load_progress
    each_student(terms) { |user, courses| consider_student(user, courses) }
  end

  # Units per band and edit type, and what the run did.
  def report
    cells = BANDS.keys.product(EDIT_TYPES).to_h { |cell| [cell.join('/'), @counts[cell]] }
    { sample_name:, quota_per_cell: @quota, cells:, run: @stats.merge(visited: @visited.size),
      skipped: skipped.pluck(:reason).map { |reason| reason.sub(/:.*\z/m, '') }.tally }
  end

  private

  def enwiki
    @enwiki ||= Wiki.get_or_create(language: 'en', project: 'wikipedia')
  end

  def load_progress
    @counts = Hash.new(0)
    @per_student = Hash.new(0)
    @pages = Hash.new { |hash, key| hash[key] = Set.new }
    @seen = Set.new
    AiDetectionSample.where(sample_name:).find_each { |unit| remember_unit(unit) }
    @setting = Setting.find_or_initialize_by(key: "short_student_edits/#{sample_name}")
    # Runs before 2026-12-02 saved a plain list, 'visited', until it outgrew the column.
    value = @setting.value || {}
    @visited = (value.fetch('visited', []) + PackedIds.unpack(value['visited_ids'])).to_set
  end

  def remember_unit(unit)
    user = unit.metadata['user']
    @counts[[unit.factors['band'], unit.factors['edit_type']]] += 1
    @per_student[user] += 1
    @pages[user] << unit.metadata['page_id']
    @seen << unit.rev_id
  end

  def save_visited(user)
    @visited << user.id
    @setting.update!(value: { 'visited_ids' => PackedIds.pack(@visited) })
  end

  # Each student once, with [course id, campaign slug] for each of their English Wikipedia
  # courses in the pre-ChatGPT terms given.
  def each_student(terms)
    students = @finder.students(terms.select { |slug| self.class.term_attributes(slug).present? })
    students.keys.sort.shuffle(random: Random.new(@seed)).each do |user_id|
      break if done?
      next if @visited.include?(user_id)

      yield User.find(user_id), students[user_id]
    end
  end

  def done?
    @stats[:fetched] >= @max_fetches ||
      BANDS.keys.product(EDIT_TYPES).all? { |band, type| full?(band, type) }
  end

  # A student whose listing fails is left unvisited, so the next run tries them again.
  def consider_student(user, courses)
    edits = student_edits(user, courses)
    return skip(user.username, 'contributions unavailable') unless edits

    @stats[:students] += 1
    edits.first(FETCHES_PER_STUDENT).each do |edit|
      break if done? || @per_student[user.username] >= PER_STUDENT
      next if used?(edit, user)

      consider_edit(user, edit)
    end
    save_visited(user) unless @stats[:fetched] >= @max_fetches
  end

  def student_edits(user, courses)
    edits = @finder.student_edits(user.username, courses)&.reject { |edit| used?(edit, user) }
    return unless edits

    @stats[:candidates] += edits.size
    edits.sort_by { |edit| edit['revid'] }.shuffle(random: Random.new(@seed + user.id))
  end

  # Already in the sample, on a core page, or on a page this student already has a unit for.
  def used?(edit, user)
    @core_pages ||= @finder.core_page_ids
    @seen.include?(edit['revid']) || @core_pages.include?(edit['pageid']) ||
      @pages[user.username].include?(edit['pageid'])
  end

  def consider_edit(user, edit)
    return skip(edit['revid'], 'page creation') if edit['parentid'].to_i.zero?

    @stats[:fetched] += 1
    plaintext = GetRevisionPlaintext.new(edit['revid'], enwiki, diff_mode: true,
                                         from_rev: edit['parentid'])
    summary = plaintext.diff_extractor && DiffEditSummary.new(plaintext.diff_extractor)
    reason = rejection(plaintext, summary)
    return skip(edit['revid'], reason) if reason

    add_edit_unit(user, edit, plaintext, summary)
  rescue MediawikiApi::ApiError, Faraday::Error => e
    skip(edit['revid'], "fetch failed: #{e.class}: #{e.message}")
  end

  # Why an edit can't be a unit, or nil.
  def rejection(plaintext, summary)
    return 'no diff' unless summary
    return 'moved text' if plaintext.diff_extractor.moved_text?
    return 'several places' if summary.hunk_count > 1

    text_rejection(plaintext.plain_text.to_s, summary)
  end

  def text_rejection(text, summary)
    sentences = ProseSentences.new(text).count
    return 'core text' if @finder.core_text_shas.include?(Digest::SHA256.hexdigest(text))
    return 'no prose' if sentences.zero? || summary.new_prose_words.zero?
    return "over #{MAX_WORDS} words" if text.split.size > MAX_WORDS
    return 'copyedit' if copyedit?(summary)

    band = band_for(sentences)
    "#{band}/#{summary.edit_type} full" if full?(band, summary.edit_type)
  end

  def copyedit?(summary)
    summary.edit_type == 'edit' && summary.changed_fraction.to_f < MIN_CHANGED_FRACTION
  end

  def band_for(sentences)
    BANDS.find { |_band, range| range.cover?(sentences) }.first
  end

  def full?(band, type)
    @counts[[band, type]] >= @quota
  end

  def add_edit_unit(user, edit, plaintext, summary)
    sentences = ProseSentences.new(plaintext.plain_text).count
    reverted = edit['tags'].to_a.include?('mw-reverted').to_s
    unit = create_unit(**edit_unit_attributes(edit, plaintext),
                       factors: { 'edit_type' => summary.edit_type, 'band' => band_for(sentences),
                                  'sentences' => sentences.to_s, 'reverted_later' => reverted },
                       metadata: edit_metadata(user, edit, plaintext, summary))
    remember_unit(unit)
  end

  def edit_unit_attributes(edit, plaintext)
    revid = edit['revid']
    parent = edit['parentid']
    { wiki: enwiki, rev_id: revid, from_rev_id: parent, diff_mode: true,
      plain_text: plaintext.plain_text, url: unit_url(enwiki, revid, parent, true),
      source_text: plaintext.changed_wikitext.presence, source_format: AiDetectionSample::WIKITEXT,
      course_id: edit['course_id'], campaign_slug: edit['campaign_slug'], namespace: 0,
      **self.class.term_attributes(edit['campaign_slug']) }
  end

  # What generating the edit's AI partner needs: the page and where in it the edit went,
  # and for an edit of existing text, the text it replaced.
  def edit_metadata(user, edit, plaintext, summary)
    { 'user' => user.username, 'page_id' => edit['pageid'], 'title' => edit['title'],
      'timestamp' => edit['timestamp'], 'sizediff' => edit['sizediff'],
      'comment' => edit['comment'], 'tags' => edit['tags'],
      'change_kinds' => plaintext.diff_extractor.changes.map { |change| change[:kind].to_s }.tally,
      'first_changed_line' => summary.first_changed_line,
      'new_prose_words' => summary.new_prose_words, 'changed_fraction' => summary.changed_fraction,
      'replaced_text' => summary.replaced_text.presence }
  end
end
