import React, { useEffect, useRef, useState } from 'react';
import { forEach, union } from 'lodash-es';

// Components
import ArticleViewerLegend from '@components/common/ArticleViewer/authorship/ArticleViewerLegend.jsx';

// Helpers
import AuthorshipURLBuilder from '@components/common/ArticleViewer/authorship/AuthorshipURLBuilder';
import AuthorshipAPI from '@components/common/ArticleViewer/authorship/AuthorshipAPI';

// Constants
import colors from '@components/common/ArticleViewer/authorship/colors';
import { isWikiwhoSupported } from '@components/common/ArticleViewer/authorship/wikiwhoLanguages';

/*
  WhoColor authorship-highlighting feature for the ArticleViewer shell.

  This hook owns everything WhoColor-specific: fetching the WikiWho coloring HTML
  (with retry/backoff/cooldown), post-processing its per-token spans into
  `highlightedHtml`, resolving MediaWiki user IDs, reconciling contributors whose
  edits couldn't be highlighted, and building the per-user legend.

  It plugs into ArticleViewerShell as that shell's injected highlight feature: the
  shell drives it through `parsedSettle` (bumped whenever the shell's parsed-article
  fetch settles, after redirect resolution) and `revisionId`, and renders what this
  hook returns — `{ html, legend, buttonLabel, pending }`. The shell knows nothing
  about authorship; a different feature (e.g. claim verification) can supply its own
  hook with the same contract.
*/
// Position of the editor id inside a WhoColor token tuple:
// [conflict_score, str, o_rev_id, in, out, editor, age]. For registered editors
// that id is the MediaWiki user id; anonymous editors get a hashed stand-in.
const TOKEN_EDITOR_INDEX = 5;

const useAuthorshipHighlighting = ({
  article, course, users, assignedUsers, showArticleFinder,
  isOpen, revisionId, parsedSettle, fetchArticleDetails, requestTitleVerification,
}) => {
  const [highlightedHtml, setHighlightedHtml] = useState(null);
  const [whoColorHtml, setWhoColorHtml] = useState(null);
  const [whoColorEditors, setWhoColorEditors] = useState(null);
  const [usersState, setUsersState] = useState([]);
  const [userIdsFetched, setUserIdsFetched] = useState(false);
  const [userIdsFailed, setUserIdsFailed] = useState(false);
  const [unhighlightedContributors, setUnhighlightedContributors] = useState([]);
  const [whoColorFailed, setWhoColorFailed] = useState(false);
  const [failureMessage, setFailureMessage] = useState(null);
  const [pending, setPending] = useState(false);

  const isFirstRevisionRender = useRef(true);

  const isWhocolorLang = () => isWikiwhoSupported(article);

  // This takes the extended_html from the whoColor API, and replaces the span
  // annotations with ones that are more convenient to style in React.
  // The matching and replacing of spans is tightly coupled to the span format
  // provided by the WhoColor API: https://github.com/WikiEducationFoundation/wikiwho_rust/blob/main/API.md
  const highlightAuthors = () => {
    let html = whoColorHtml;
    if (!html) { return; }
    // Array to store user IDs whose contributions couldn't be highlighted
    const unHighlightedUsers = [];

    forEach(usersState, (user, i) => {
      // Move spaces inside spans, so that background color is continuous
      html = html.replace(/ (<span class="editor-token.*?>)/g, '$1 ');

      // Replace each editor span for this user with one that includes their
      // username and color class.
      const prevHtml = html;
      const colorClass = colors[i];
      const styledAuthorSpan = `<span title="${user.name}" class="editor-token token-editor-${user.userid} ${colorClass}`;
      const authorSpanMatcher = new RegExp(`<span class="editor-token token-editor-${user.userid}`, 'g');
      html = html.replace(authorSpanMatcher, styledAuthorSpan);

      if (prevHtml !== html) {
        user.activeRevision = true;
      } else {
        // If highlighting failed , store the un-highlighted user's ID in the editorsID array
        unHighlightedUsers.push(user.userid);
      }
    });

    // Check if there are any editors whose contributions couldn't be highlighted
    if (unHighlightedUsers.length) {
      // If there are unhighlighted editors, call the function to check their contributions in wikitext metadata
      usersContributionExists(unHighlightedUsers);
    } else {
      const status = 'No Unhighlighted Contributors';
      // Set the status of the unhighlightedContributors state to display in the UI
      setUnhighlightedContributors([status]);
    }
    setHighlightedHtml(html);
    setPending(false);
  };

  // Function to check if contributions of unhighlighted editors exist in this revision.
  // The answer is already in the WhoColor payload that produced the HTML, so this needs
  // no request of its own — and it is necessarily scoped to the revision on screen,
  // whether that is the current version or the one the revision toggle selected.
  const usersContributionExists = (usersID) => {
    // Iterate through the list of user IDs whose contributions couldn't be highlighted
    usersID.forEach((userID) => {
      // If the editor owns tokens in this revision, their work is present but
      // wasn't highlightable; otherwise none of this revision's text is theirs.
      if (whoColorEditors?.has(userID.toString())) {
        // Add the user ID to the unhighlightedContributors state to display in the UI
        setUnhighlightedContributors(x => [...x, userID]);
      } else {
        const status = `No contributions found in this version for user ID ${userID}`;
        setUnhighlightedContributors(x => [...x, status]);
      }
    });
  };

  const fetchWhocolorHtml = () => {
    const builder = new AuthorshipURLBuilder({ article });
    const api = new AuthorshipAPI({ builder });
    setPending(true);
    // Only text written since the course began can be course work.
    api.fetchWhocolorHtml(revisionId, course?.start)
      .then((response) => {
        // Keep only the editor ids: the token list is large and nothing here needs
        // more than membership. Set before the html, so the [whoColorHtml] effect
        // that runs highlightAuthors always sees it.
        //
        // The payload's much smaller `present_editors` is not a substitute for the
        // token list. WhoColor accumulates it while annotating the wikitext and skips
        // any token it can't place, so it degrades in exactly the cases this fallback
        // exists to describe. `tokens` comes straight from WikiWho, independent of
        // that annotator.
        setWhoColorEditors(new Set((response.tokens || []).map(token => token[TOKEN_EDITOR_INDEX])));
        setWhoColorHtml(response.html);
      }).catch((error) => {
        setWhoColorFailed(true);
        setFailureMessage(error.message);
        setPending(false);
        // Only trigger title verification for failures that may be caused by title changes.
        // If WhoColor is simply not ready/available (our API throws a specific message),
        // do NOT re-verify the title to avoid infinite re-requests.
        const unavailablePattern = /^Request failed after \d+ attempts/;
        const cooldownPattern = /WhoColor temporarily unavailable; retry later/;
        if (unavailablePattern.test(error.message) || cooldownPattern.test(error.message)) {
          requestTitleVerification(false);
        } else {
          // For other errors (eg, 404s after redirects), allow one title verification pass
          requestTitleVerification(true);
        }
      });
  };

  // These are mediawiki user ids, and don't necessarily match the dashboard
  // database user ids, so we must fetch them by username from the wiki.
  const fetchUserIds = () => {
    /*
      if articleViewer is accessed through Students/Editors tab, a combination
      of both assignedUsers and users will be passed to the URLBuilder.
      However, if the articleViewer is accessed through any other tab. Only the users prop will be passed
      to the URLBuilder as the assignedUsers prop would be undefined.
      In this case, the users prop will be combined with an empty array.
     */
    const allUsers = union(assignedUsers || [], users);
    if (!allUsers || !allUsers.length) {
      setUsersState([]);
      setUserIdsFetched(true);
      return;
    }
    const builder = new AuthorshipURLBuilder({ article, users: allUsers });
    const api = new AuthorshipAPI({ builder });
    api.fetchUserIds()
      .then((response) => {
        response.query.users.forEach((user) => {
          user.name = decodeURIComponent(user.name);
          user.activeRevision = false;
        });
        setUsersState(response.query.users);
        setUserIdsFetched(true);
      }).catch((error) => {
        setFailureMessage(error.message);
        setWhoColorFailed(true);
        // Nothing to highlight with, but the article can still be shown and
        // the spinner must not wait for ids that will never come.
        setUserIdsFailed(true);
      });
  };

  // Load contributor usernames when the viewer opens without them, then fetch the
  // MediaWiki user IDs once usernames are available. The `[isOpen, users]` effect
  // is deliberately not finder-guarded (matching the legacy behavior where finder
  // mode still resolves user IDs so highlighting works without a legend).
  useEffect(() => {
    if (isOpen && !users && !showArticleFinder) {
      fetchArticleDetails();
    }
  }, [isOpen]);

  useEffect(() => {
    if (isOpen && users && !userIdsFetched) {
      fetchUserIds();
    }
  }, [isOpen, users]);

  // The shell fetches the parsed article (resolving redirects). Once it settles we
  // fetch WhoColor for the (now-resolved) title, or mark a failure if the parse failed.
  useEffect(() => {
    if (!parsedSettle) { return; }
    if (parsedSettle.ok) {
      // Clear any prior failure so a recovery (e.g. after title verification) returns
      // the legend to its loading state before the fresh data arrives.
      setWhoColorFailed(false);
      if (isWhocolorLang()) {
        fetchWhocolorHtml();
      }
    } else {
      setWhoColorFailed(true);
      setFailureMessage(parsedSettle.message);
    }
  }, [parsedSettle?.id]);

  // Highlighting needs the MediaWiki user ids as much as the WhoColor HTML: run
  // with an empty `usersState` it colors nothing, reports "No Unhighlighted
  // Contributors" and clears the spinner as if everything had loaded. The ids
  // are looked up once `users` is known, so wait for that lookup to settle,
  // either way. Finder mode never asks for them (it skips fetchArticleDetails),
  // so there is nothing to wait for there.
  const userIdsSettled = userIdsFetched || userIdsFailed || (!users && showArticleFinder);

  // Wait for the whocolor HTML and the user ids before highlighting
  useEffect(() => {
    if (whoColorHtml && userIdsSettled) {
      highlightAuthors();
    }
  }, [whoColorHtml, userIdsSettled]);

  // On a revision toggle, drop the previous coloring; the shell's parsed refetch
  // bumps parsedSettle, which re-fetches WhoColor for the new revision.
  useEffect(() => {
    if (isFirstRevisionRender.current) {
      isFirstRevisionRender.current = false;
      return;
    }
    setHighlightedHtml(null);
    setWhoColorHtml(null);
    setWhoColorEditors(null);
    setUnhighlightedContributors([]);
  }, [revisionId]);

  // Determine the Article Viewer Legend status based on what information
  // has returned from various API calls.
  let legend = null;
  if (!showArticleFinder) {
    let legendStatus;
    if (highlightedHtml && unhighlightedContributors.length) {
      legendStatus = 'ready';
    } else if (whoColorFailed) {
      legendStatus = 'failed';
    } else if (isWhocolorLang()) {
      legendStatus = 'loading';
    }

    legend = (
      <ArticleViewerLegend
        article={article}
        users={usersState}
        colors={colors}
        status={legendStatus}
        failureMessage={failureMessage}
        unhighlightedContributors={unhighlightedContributors}
      />
    );
  }

  const buttonLabel = isWhocolorLang()
    ? I18n.t('articles.show_current_version_with_authorship_highlighting')
    : null;

  return {
    html: highlightedHtml || whoColorHtml || null,
    legend,
    buttonLabel,
    pending,
  };
};

export default useAuthorshipHighlighting;
