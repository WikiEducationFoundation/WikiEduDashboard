import ArticleViewerAPI from '@components/common/ArticleViewer/utils/ArticleViewerAPI';
import { ensureOk } from '~/app/assets/javascripts/utils/request';

// Simple in-memory cooldown cache to avoid hammering the WhoColor API when
// data is not yet available. Keyed by language|title|revision.
// Values are timestamps (ms) of last terminal failure.
const WHO_COLOR_FAILURE_CACHE = new Map();
const WHO_COLOR_COOLDOWN_MS = 5 * 60 * 1000; // 5 minutes

// The authorship/WhoColor side of the article-viewer API. Extends ArticleViewerAPI
// to reuse its HTML/link processing and fetch-response helpers. The shell never
// imports this; only the authorship feature does.
export class AuthorshipAPI extends ArticleViewerAPI {
  // This function sets up a timer for the request to the highlighting
  // API endpoint so that we can make requests on a delay.
  __wikiwhoColorURLTimedRequestPromise(timeout, lastRevisionId, since) {
    const url = this.builder.wikiwhoColorURL(lastRevisionId);
    const sinceParam = since ? `&since=${encodeURIComponent(since)}` : '';
    return new Promise((resolve, reject) => {
      const headers = { 'Content-Type': 'application/javascript' };
      setTimeout(() => {
        fetch(`${url}?origin=*${sinceParam}`, { headers })
          .then(ensureOk)
          .then(resolve)
          .catch(reject);
      }, timeout * 1000);
    });
  }

  // `since` (an ISO 8601 time) tells the service that the authors of older text
  // aren't needed, so it doesn't have to analyze the article's whole history.
  // WikiWho falls back to the full article history above 2,000 revisions since then.
  fetchWhocolorHtml(lastRevisionId, since) {
    let attempts = 0;
    const MAX_RETRY_ATTEMPTS = 5;

    // Before attempting network calls, short-circuit if we recently exhausted retries
    // for the same article+revision.
    const language = this.builder.article?.language;
    const title = this.builder.article?.title;
    const revisionKey = `${language}|${title}|${lastRevisionId || 0}`;
    const lastFailureAt = WHO_COLOR_FAILURE_CACHE.get(revisionKey);
    if (lastFailureAt && (Date.now() - lastFailureAt) < WHO_COLOR_COOLDOWN_MS) {
      return Promise.reject(new Error('WhoColor temporarily unavailable; retry later (cooldown active).'));
    }

    // This function is defined in this way so that the variable name
    // will be hoisted, allowing it to call itself.
    function colorURLRequest(attempt = 0) {
      // Exponential backoff with jitter (in seconds). First attempt has no delay.
      const baseDelay = attempt === 0 ? 0 : Math.min(30, 2 ** (attempt - 1));
      const jitter = attempt === 0 ? 0 : Math.random() * 0.5; // up to 0.5s extra
      const delaySeconds = baseDelay + jitter;

      return this.__wikiwhoColorURLTimedRequestPromise(delaySeconds, lastRevisionId, since)
        .then(response => response.json())
        .then((response) => {
          if (response.success) return Promise.resolve(response);

          // If the data isn't already available on the wikiwho server,
          // it may return a 200 response with `success: false`.
          // In this case, we will retry a few times.
          attempts += 1;
          if (attempts <= MAX_RETRY_ATTEMPTS) return colorURLRequest.call(this, attempts);

          // Handle the case when the key 'info' is not present in response.
          const info = response.info ? response.info : '';

          // Record terminal failure to cooldown subsequent attempts for this revision.
          WHO_COLOR_FAILURE_CACHE.set(revisionKey, Date.now());

          const err = `Request failed after ${MAX_RETRY_ATTEMPTS} attempts. ${info}`;
          throw new Error(err);
        });
    }

    return colorURLRequest.call(this)
      .then((response) => {
        // The shell's __processHtml does the relative-link rewriting; if the
        // WhoColor payload lacked HTML, surface a failure marker (as before).
        const processed = this.__processHtml(response.extended_html);
        if (!processed) return { whocolorFailed: true };
        // The payload's per-token authorship rides along with the HTML. It is the
        // same data the rev_content endpoint would return, already scoped to the
        // requested revision, so callers can tell "edits present but not
        // highlightable" from "no edits here" without a second request.
        return { ...processed, tokens: response.tokens };
      });
  }

  fetchUserIds() {
    const url = this.builder.wikiUserQueryURL();
    return fetch(`${url}&origin=*`, {
      headers: {
        'Content-Type': 'application/javascript'
      }
    }).then(response => this.__handleFetchResponse(response));
  }
}

export default AuthorshipAPI;
