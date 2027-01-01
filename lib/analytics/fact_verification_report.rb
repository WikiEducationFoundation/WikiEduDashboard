# frozen_string_literal: true

require_dependency "#{Rails.root}/lib/claim_verification/rounds"

# Aggregate saved responses without reading names, exporting prose, or calling
# Rounds#verification_claims (which would create missing exercise records).
class FactVerificationReport
  def initialize(campaign: nil)
    @campaign = Campaign.find_by!(slug: campaign) if campaign
    @definition = ClaimVerification::Rounds.new
  end

  def generate
    @current_claims = load_current_claims
    grouped = responses.group_by(&:round)
    legacy = grouped.delete(nil) || []
    active = grouped.slice(*round_keys).values.flatten
    progress(active).merge(
      legacy: legacy_summary(legacy),
      unknown_round_responses: grouped.except(*round_keys).values.sum(&:size),
      rounds: round_summaries(grouped)
    )
  end

  private

  def scoped(model)
    return model.all unless @campaign
    model.where(course_id: @campaign.courses.select(:id))
  end

  def responses
    scoped(VerificationClaimResponse)
      .select(:user_id, :course_id, :verification_claim_id, :round,
              :answers, :attempts, :completed_at)
      .preload(verification_claim: :wiki)
  end

  def participant(response)
    [response.course_id, response.user_id]
  end

  def round_keys
    @definition.rounds.map(&:key)
  end

  def progress(rows)
    groups = rows.group_by { |r| participant(r) }
    completed = groups.count do |_key, group|
      group.select(&:done?).map(&:round).uniq.size == round_keys.size
    end
    { participants: groups.size, completed: }
  end

  def legacy_summary(rows)
    { responses: rows.size, participants: rows.map { |r| participant(r) }.uniq.size,
      verdicts: rows.filter_map { |r| r.answer('verdict') }.tally,
      source_access: access_counts(rows) }
  end

  # A student can finish a round and leave before saving anything in the next.
  # Look for the same student in the same course, even if campaign totals match.
  def round_summaries(grouped)
    @definition.rounds.map do |round|
      rows = grouped.fetch(round.key, [])
      summary = round_summary(round, rows)
      following = @definition.rounds[round.number]
      if following
        finished = rows.select(&:done?).map { |r| participant(r) }.uniq
        started = grouped.fetch(following.key, []).map { |r| participant(r) }
        summary[:no_next_response] = (finished - started).size
      end
      summary
    end
  end

  def round_summary(round, rows)
    by_claim = rows.group_by { |r| configured_claim(round, r.verification_claim) }
    claims = round.claims.map do |claim|
      responses = by_claim.fetch(claim, [])
      first_verdicts = responses.filter_map { |r| r.attempts.first&.fetch('verdict') }.tally
      counts(responses, round).merge(label: claim.label, first_verdicts:)
    end
    counts(rows, round).merge(number: round.number, key: round.key, claims:,
                              unmatched_responses: by_claim.fetch(nil, []).size)
  end

  def configured_claim(round, claim)
    return unless @definition.round_for(claim) == round
    round.claims.find { |item| item.matches?(claim) }
  end

  # A switch can leave several responses in one round. Group before counting
  # people, but keep access and skip counts at the individual claim level.
  def counts(rows, round)
    groups = rows.group_by { |r| participant(r) }.values
    completion(groups).merge(accuracy(groups, round),
                             attempts: rows.sum { |r| r.attempts.size },
                             skipped: rows.count { |r| skipped?(r) },
                             source_access: access_counts(rows), transitions: transitions(rows))
  end

  def completion(groups)
    finished = groups.filter_map { |group| group.find(&:done?) }
    { participants: groups.size, completed: finished.size, open: groups.size - finished.size,
      disagreed: finished.count { |r| r.answer('disagreement').present? } }
  end

  # A correct check ends the round. A first try on a replacement claim
  # isn't a first try for the round if another claim was already checked.
  def accuracy(groups, round)
    outcomes = groups.filter_map { |group| outcome(group, round) }.tally
    { checked: outcomes.values.sum, first_correct: outcomes.fetch(:first, 0),
      eventual_correct: outcomes.values.sum - outcomes.fetch(:miss, 0),
      correct_on_retry: outcomes.fetch(:retry, 0),
      correct_on_new_claim: outcomes.fetch(:switch, 0) }
  end

  def outcome(group, round)
    checked = group.select { |r| r.attempts.any? }
    return if checked.empty?
    correct = checked.find do |response|
      response.done? && response.answer('disagreement').blank? &&
        response.attempts.last['verdict'] == round.correct_verdict
    end
    return :miss unless correct
    return :retry if correct.attempts.size > 1
    checked.one? ? :first : :switch
  end

  def access_counts(rows)
    rows.filter_map { |r| r.answer('source_access') }.tally
  end

  # Same definition as the instructor's response list. A claim can be
  # resumed, so this is a snapshot, not the number of clicks on "skip".
  def skipped?(response)
    !response.done? && @current_claims[participant(response)] != response.verification_claim_id
  end

  def load_current_claims
    scoped(VerificationClaimAssignment).pluck(:course_id, :user_id, :verification_claim_id)
                                       .to_h { |course, user, claim| [[course, user], claim] }
  end

  # Do not infer a sequence across two claims. An attempt belongs to the
  # claim whose feedback the student saw.
  def transitions(rows)
    rows.flat_map do |response|
      response.attempts.each_cons(2).map { |a, b| "#{a['verdict']} -> #{b['verdict']}" }
    end.tally.sort.to_h
  end
end
