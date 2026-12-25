import * as types from '../constants';
import API from '../utils/api.js';
import { getRevisionRange } from '../utils/mediawiki_revisions_utils';
import { toWikiDomain } from '../utils/wiki_utils';
import { find } from 'lodash-es';

const resolveWikiBaseUrl = ({ language, project, apiUrl } = {}) => {
  if (apiUrl) {
    return apiUrl.replace(/\/w\/api\.php\/?$/, '').replace(/\/$/, '');
  }
  if (project) {
    return `https://${toWikiDomain({ language, project })}`;
  }
  return 'https://en.wikipedia.org';
};

// This action uses the Thunk middleware pattern: instead of returning a plain
// action object, it returns a function that takes the store dispatch function —
// which Thunk automatically provides — and can then dispatch a series of plain
// actions to be handled by the store.
// This is how actions with side effects — such as API calls — are handled in
// Redux.
export function fetchArticleDetails(articleId, courseId) {
  return async function (dispatch, getState) {
    return API.fetchArticleDetails(articleId, courseId)
      .then((response) => {
        const details = response.article_details;

        return getRevisionRange(details.apiUrl, details.articleTitle, details.editors, details.startDate, details.endDate)
          .then(async (revisionRange) => {
            // If no revisions are found (both first and last revisions are missing),
            // it may indicate a mismatch in the article title as the article was moved to a new title.
            if (!revisionRange.first_revision && !revisionRange.last_revision) {
              const { title: articleTitle, mw_page_id: article_mw_page_id, language, project } = find(
                getState().articles.articles,
                { id: articleId }
              ) || {};

              // Dispatch an action to cross-check the article title with its metadata.
              if (articleId && articleTitle && article_mw_page_id) {
                const crossCheckedArticleTitle = await dispatch(
                  crossCheckArticleTitle(articleId, articleTitle, article_mw_page_id, {
                    language,
                    project,
                    apiUrl: details.apiUrl,
                  })
                );

                // Re-fetch the article details using the cross-checked title for accuracy.
                return fetchArticleDetailsAgain(
                  crossCheckedArticleTitle || articleTitle,
                  articleId,
                  courseId,
                  dispatch
                );
              }
            }
            // With no title to cross-check (e.g. an assigned article that no one in
            // the course has edited, so it is absent from the course's articles),
            // the details must still arrive: the article viewer waits on the editor
            // list, even an empty one, before it can finish loading.
            dispatch({ type: types.RECEIVE_ARTICLE_DETAILS, articleId, details, revisionRange });
          });
      })
      .catch(response => (dispatch({ type: types.API_FAIL, data: response })));
  };
}

// Re-fetches article details using the corrected or cross-checked article title.
// This function is used when the initial fetch fails to retrieve valid revision data,
// likely due to a mismatch in the article title. It ensures the Redux store is updated
// with accurate article details and revision ranges after the re-fetch.
function fetchArticleDetailsAgain(crossCheckedArticleTitle, articleId, courseId, dispatch) {
  return API.fetchArticleDetails(articleId, courseId)
    .then((response) => {
      const details = response.article_details;

      // Calculate the revision range for the updated article title.
      return getRevisionRange(
        details.apiUrl,
        crossCheckedArticleTitle,
        details.editors,
        details.startDate,
        details.endDate
      ).then((revisionRange) => {
        // Dispatch the updated article details and revision range to Redux.
        dispatch({ type: types.RECEIVE_ARTICLE_DETAILS, articleId, details, revisionRange });
      });
    })
    .catch((response) => {
      (dispatch({ type: types.API_FAIL, data: response }));
    });
}

export function updateArticleTrackedStatus(articleId, courseId, tracked) {
  return function (dispatch) {
    return API.updateArticleTrackedStatus(articleId, courseId, tracked).then(response => (dispatch({
      type: types.UPDATE_ARTICLE_TRACKED_STATUS,
      articleId,
      tracked,
      data: response
    }))).catch(response => (dispatch({ type: types.API_FAIL, data: response })));
  };
}

export const crossCheckArticleTitle = (articleId, articleTitle, article_mw_page_id, wiki) => {
  return async (dispatch) => {
    if (!article_mw_page_id) {
      return articleTitle;
    }

    try {
      const wikiBaseUrl = resolveWikiBaseUrl(wiki);
      // Fetch the page title from the article's MediaWiki API
      const response = await fetch(
        `${wikiBaseUrl}/w/api.php?action=query&pageids=${encodeURIComponent(article_mw_page_id)}&format=json&origin=*`
      );

      if (!response.ok) {
        throw new Error(`API request failed with status ${response.status}`);
      }

      const apiResponse = await response.json();
      const wikipediaArticleTitle = apiResponse?.query?.pages?.[article_mw_page_id]?.title;

      if (wikipediaArticleTitle && wikipediaArticleTitle.replace(/ /g, '_') !== articleTitle?.replace(/ /g, '_')) {
        const encodedTitle = encodeURIComponent(wikipediaArticleTitle.replace(/ /g, '_'))
          .replace(/%2F/gi, '/')
          .replace(/%3A/gi, ':');
        const updatedUrl = `${wikiBaseUrl}/wiki/${encodedTitle}`;

        dispatch({
          type: types.UPDATE_ARTICLE_TITLE_AND_URL,
          payload: { articleId, title: wikipediaArticleTitle, url: updatedUrl },
        });

        return wikipediaArticleTitle;
      }

      return articleTitle;
    } catch (error) {
      dispatch({ type: types.API_FAIL, data: error });
      return null;
    }
  };
};

/**
 * Verifies if a given title is a valid mainspace page (existing or potential).
 *
 * Strategy:
 * 1. Build the domain based on the wiki language/project provided by the UI.
 * 2. Query MediaWiki API (action=query).
 * 3. If 'invalid' is present: The title contains illegal characters.
 * 4. Check 'ns' (namespace): Must be 0 for mainspace.
 * 5. 'missing' is ALLOWED: This supports assigning articles that don't exist yet.
 */

export const verifyMainSpaceArticle = (articleTitle, language, project) => {
  return async (dispatch) => {
    try {
      // Logic check: The UI should always provide these from the course settings or picker
      if (!language || !project) {
        return { valid: false, error: 'Language and project must be provided for article validation' };
      }
      const title = articleTitle.trim();

      if (!title) {
        return { valid: false, error: 'Article title is required.' };
      }

      // Handle Incubator and multi-domain logic
      let domain;
      if (project === 'wikimedia' && title.toLowerCase().startsWith('wp/')) {
        domain = 'incubator.wikimedia.org';
      } else if (['wikimedia', 'wikisource', 'wiktionary'].includes(project)) {
        domain = (language === 'wwww' || language === 'meta' || project === 'wikimedia')
          ? `${project}.org`
          : `${language}.${project}.org`;
      } else {
        domain = `${language}.${project}.org`;
      }

      // Query article information from mediawiki based on the project home_wiki
      const apiUrl = `https://${domain}/w/api.php?action=query&titles=${encodeURIComponent(title)}&format=json&origin=*`;

      const response = await fetch(apiUrl);

      if (!response.ok) {
        throw new Error(`API request failed with status ${response.status}`);
      }
      const data = await response.json();
      // Extract the page information for the specific revision
      const pages = data?.query?.pages;
      const page = pages ? Object.values(pages)[0] : null;

      if (!page) return { valid: false, message: I18n.t('assignments.wiki_api_unreachable') };

      // Check for illegal characters (e.g. [ ] { } | )
      if (page.invalid !== undefined) {
        return { valid: false, message: I18n.t('assignments.invalid_title_format', { title }) };
      }

      // Block non-mainspace (Categories, User pages, etc.)
      if (page.ns !== 0) {
        return { valid: false, message: I18n.t('assignments.not_mainspace_article', { title }) };
      }

      return { valid: true };
    } catch (error) {
      dispatch({ type: types.API_FAIL, data: error });
      return { valid: false, message: I18n.t('assignments.unable_to_verify_article') };
    }
  };
};

export const setPageviewDisplayMode = mode => ({
  type: types.SET_PAGEVIEW_DISPLAY_MODE,
  mode
});
