import request from '~/app/assets/javascripts/utils/request';

// The claim-verification side of the article viewer. Unlike authorship (which
// hits cross-site Wikimedia APIs), these hit our own course-scoped Rails
// endpoints: the exercise state (the rounds and the student's progress through
// them), taking a claim on, checking verdicts, and an article's parsed HTML
// with cited claims tagged. The shell never imports this; only the claim
// feature does.
export class ClaimVerificationAPI {
  constructor({ courseSlug }) {
    this.courseSlug = courseSlug;
  }

  // Course slugs contain slashes (School/Title_(Term)); the route glob matches
  // them, so the slug goes into the path unescaped, matching the rest of the
  // course SPA's URLs.
  basePath() {
    return `/courses/${this.courseSlug}/verify_claim`;
  }

  fetchState() {
    return request(`${this.basePath()}/state`)
      .then(response => this.__json(response, 'Exercise state request failed'));
  }

  // The article is rendered at the flagged revision; its pre-harvested claims are
  // tagged in the returned HTML.
  fetchAnnotatedArticle(articleId, mwRevId) {
    return request(`${this.basePath()}/annotated_article?article_id=${articleId}&mw_rev_id=${mwRevId}`)
      .then(response => this.__json(response, 'Annotated article request failed'));
  }

  // The claim is already in the pool; we assign the chosen one by id.
  take({ articleId, verificationClaimId }) {
    const body = JSON.stringify({ article_id: articleId, verification_claim_id: verificationClaimId });
    return request(`${this.basePath()}/take`, { method: 'POST', body })
      .then(response => this.__json(response, 'Take claim request failed'));
  }

  // Check a verdict on the claim taken in the current round, along with the
  // find-the-source answers. Resolves to { response, exercise_complete }, the
  // response carrying whether the verdict was correct and its feedback.
  check(claimId, answers) {
    const body = { ...answers, verification_claim_id: claimId };
    return this.__post('check', body, 'Check verdict request failed');
  }

  // Say why the student disagrees with the feedback on a wrong verdict, which
  // finishes the round. Resolves like check().
  disagree(claimId, disagreement) {
    const body = { verification_claim_id: claimId, disagreement };
    return this.__post('disagree', body, 'Disagree request failed');
  }

  // Leave the claim taken in the current round for another, keeping what the
  // student found about its source (the find-the-source answers). The
  // server answers with no content, so this resolves to nothing.
  skip(claimId, answers) {
    const body = JSON.stringify({ ...answers, verification_claim_id: claimId });
    return request(`${this.basePath()}/skip`, { method: 'POST', body })
      .then((response) => {
        if (response.ok) { return; }
        const error = new Error(`Skip claim request failed [${response.status}]`);
        error.status = response.status;
        throw error;
      });
  }

  // The end-of-exercise comments box.
  saveComments(comments) {
    return this.__post('comments', { comments }, 'Save comments request failed');
  }

  // Everyone's responses, for the instructor view. The explicit .json matters:
  // the bare path is the instructor view's own SPA page.
  fetchResponses() {
    return request(`${this.basePath()}/responses.json`)
      .then(response => this.__json(response, 'Responses request failed'));
  }

  __post(path, payload, message) {
    return request(`${this.basePath()}/${path}`, { method: 'POST', body: JSON.stringify(payload) })
      .then(response => this.__json(response, message));
  }

  __json(response, message) {
    if (!response.ok) {
      // Carry the HTTP status so callers can tailor the message (eg a 403 from
      // taking a claim in a course the user isn't enrolled in).
      const error = new Error(`${message} [${response.status}]`);
      error.status = response.status;
      throw error;
    }
    return response.json();
  }
}

export default ClaimVerificationAPI;
