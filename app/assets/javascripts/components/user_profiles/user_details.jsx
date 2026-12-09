import React, { useState, useEffect, useMemo } from 'react';
import PropTypes from 'prop-types';
import { Link, useParams } from 'react-router-dom';
import API from '../../utils/api.js';
import Loading from '../common/loading.jsx';
import ProfileDownloadButtons from './profile_download_buttons.jsx';
import { toWikiDomain } from '../../utils/wiki_utils';
import { bytesToWords } from '../../utils/wordcount_utils';

const columnsByMetric = {
  articles: ['article', 'language', 'type', 'view'],
  words: ['article', 'language', 'words', 'view'],
  references: ['article', 'language', 'references', 'view']
};

const defaultParams = {
  wiki: 'all',
  newness: 'both'
};

const getSearchParam = (key, fallback) => {
  if (typeof window === 'undefined') return fallback;
  return new URLSearchParams(window.location.search).get(key) || fallback;
};

const wikiValueToFilter = (value) => {
  if (!value || value === 'all') return { project: 'all' };

  const [language, project] = value.split('.');
  if (project) return { language, project };

  return { language: null, project: value };
};

const wikiFilterToValue = (wikiFilter) => {
  if (wikiFilter.language) {
    return `${wikiFilter.language}.${wikiFilter.project}`;
  }

  return wikiFilter.project;
};

const matchesWikiFilter = (article, wikiFilter) => {
  if (!wikiFilter || wikiFilter.project === 'all') return true;

  const articleLanguage = article.language || article.wiki_language || null;
  const articleProject = article.project || null;
  return articleLanguage === wikiFilter.language && articleProject === wikiFilter.project;
};

const matchesNewnessFilter = (article, newnessFilter) => {
  switch (newnessFilter) {
    case 'new':
      return !!article.new_article;
    case 'existing':
      return !article.new_article;
    default:
      return true;
  }
};

const getWikiOptions = (articles) => {
  const seen = new Set();
  const options = [];

  articles.forEach((article) => {
    const language = article.language || article.wiki_language || '';
    const project = article.project || '';
    if (!project) return;

    const value = language ? `${language}.${project}` : project;
    if (seen.has(value)) return;

    seen.add(value);
    options.push({ value, label: value });
  });

  return options.sort((a, b) => a.label.localeCompare(b.label));
};

// Totals a stat over the listed articles, or returns null if any of them lacks it,
// so that a partial sum is never shown as a course total. Shared articles on
// legacy-path courses have no per-user figures.
const sumArticleStat = (articles, key) => {
  if (articles.some(article => article[key] == null)) return null;
  return articles.reduce((total, article) => total + Number(article[key]), 0);
};

// Sums the characters before converting, so the total isn't lowered by
// rounding each article down on its own.
const sumArticleWords = (articles, bytesPerWord) => {
  const characters = sumArticleStat(articles, 'character_sum');
  if (characters === null) return null;
  return bytesToWords(characters, bytesPerWord);
};

const updateSearchParams = (filter, value) => {
  if (typeof window === 'undefined') return;

  const params = new URLSearchParams(window.location.search);
  if (defaultParams[filter] === value) {
    params.delete(filter);
  } else {
    params.set(filter, value);
  }

  const search = params.toString();
  const nextUrl = search ? `${window.location.pathname}?${search}` : window.location.pathname;
  window.history.replaceState(null, null, nextUrl);
};

const UserDetails = ({ username }) => {
  const encodedUsername = encodeURIComponent(username);
  const { metric } = useParams();
  const [loading, setLoading] = useState(true);
  const [coursesData, setCoursesData] = useState([]);
  const [wikiFilter, setWikiFilter] = useState(() => wikiValueToFilter(getSearchParam('wiki', defaultParams.wiki)));
  const [newnessFilter, setNewnessFilter] = useState(() => getSearchParam('newness', defaultParams.newness));

  useEffect(() => {
    let cancelled = false;
    setLoading(true);

    API.fetchUserArticles(encodedUsername)
      .then((data) => {
        if (cancelled) return;
        setCoursesData(data.articles_by_course || []);
        setLoading(false);
      })
      .catch(() => {
        if (cancelled) return;
        setCoursesData([]);
        setLoading(false);
      });
    return () => {
      cancelled = true;
    };
  }, [encodedUsername]);

  const allArticles = useMemo(
    () => coursesData.flatMap(courseGroup => (courseGroup.articles || [])),
    [coursesData]
  );

  const wikiOptions = useMemo(() => getWikiOptions(allArticles), [allArticles]);
  const newnessFilterEnabled = useMemo(
    () => allArticles.some(a => a.new_article) && allArticles.some(a => !a.new_article),
    [allArticles]
  );

  useEffect(() => {
    // Until the articles load, there is nothing to tell whether the filter applies.
    if (loading) return;
    if (!newnessFilterEnabled && newnessFilter !== 'both') {
      setNewnessFilter('both');
      updateSearchParams('newness', 'both');
    }
  }, [loading, newnessFilterEnabled, newnessFilter]);

  const filteredCoursesData = useMemo(() => {
    const activeNewnessFilter = newnessFilterEnabled ? newnessFilter : 'both';

    return coursesData
      .map((courseGroup) => {
        const articles = courseGroup.articles || [];
        const filteredArticles = articles.filter((article) => {
          return matchesWikiFilter(article, wikiFilter) && matchesNewnessFilter(article, activeNewnessFilter);
        });

        if (filteredArticles.length === 0) return null;

        // The server's course totals stand unless the filters hide some of its articles.
        const isFiltered = filteredArticles.length < articles.length;
        return {
          ...courseGroup,
          word_count: isFiltered ? sumArticleWords(filteredArticles, courseGroup.bytes_per_word) : courseGroup.word_count,
          references_count: isFiltered ? sumArticleStat(filteredArticles, 'references_count') : courseGroup.references_count,
          articles_edited: filteredArticles.length,
          articles: filteredArticles,
        };
      })
      .filter(Boolean);
  }, [coursesData, wikiFilter, newnessFilter, newnessFilterEnabled]);

  const contribWikiDomain = useMemo(() => {
    if (wikiFilter && wikiFilter.project && wikiFilter.project !== 'all') {
      return toWikiDomain(wikiFilter);
    }
    const firstArticle = allArticles[0];
    if (firstArticle) {
      return toWikiDomain({
        language: firstArticle.wiki_language || firstArticle.language,
        project: firstArticle.project
      });
    }
    return 'en.wikipedia.org';
  }, [wikiFilter, allArticles]);

  const hasAnyArticles = allArticles.length > 0;
  const hasNoFilteredResults = hasAnyArticles && filteredCoursesData.length === 0;

  const onWikiChange = (e) => {
    const value = e.target.value;
    updateSearchParams('wiki', value);
    setWikiFilter(wikiValueToFilter(value));
  };

  const onNewnessChange = (e) => {
    const value = e.target.value;
    updateSearchParams('newness', value);
    setNewnessFilter(value);
  };

  if (loading) {
    return <Loading />;
  }

  let title = I18n.t('user_profiles.detailed_impact');
  if (metric === 'words') title = I18n.t('user_profiles.words_added_per_article');
  if (metric === 'references') title = I18n.t('user_profiles.references_added_per_article');
  if (metric === 'articles') title = I18n.t('user_profiles.articles_edited_detail');

  const summaryLabels = {
    articles: I18n.t('user_profiles.summary_articles'),
    words: I18n.t('user_profiles.summary_words'),
    references: I18n.t('user_profiles.summary_references')
  };
  const summaryLabel = summaryLabels[metric] || summaryLabels.articles;
  const visibleColumns = columnsByMetric[metric] || columnsByMetric.articles;
  const showWikiFilter = wikiOptions.length > 1 || wikiFilter.project !== 'all';
  const showNewnessFilter = newnessFilterEnabled || newnessFilter !== 'both';
  const showFilters = showWikiFilter || showNewnessFilter;

  const renderHeaderCell = (column) => {
    if (column === 'article') return I18n.t('articles.article_title');
    if (column === 'language') return I18n.t('articles.language');
    if (column === 'words') return I18n.t('metrics.word_count');
    if (column === 'references') return I18n.t('metrics.references_count');
    if (column === 'type') return I18n.t('user_profiles.type');
    return I18n.t('articles.view');
  };

  const renderBodyCell = (article, column) => {
    if (column === 'article') {
      return (
        <td className="user-details-table__title">
          <span>{article.title}</span>
        </td>
      );
    }

    if (column === 'language') {
      return <td className="user-details-table__value">{article.language || article.wiki_language || I18n.t('user_profiles.language_not_available')}</td>;
    }

    if (column === 'words') return <td className="user-details-table__value">{article.word_count != null ? article.word_count : '-'}</td>;
    if (column === 'references') return <td className="user-details-table__value">{article.references_count != null ? article.references_count : '-'}</td>;
    if (column === 'type') {
      return (
        <td className="user-details-table__value">
          {article.new_article
            ? I18n.t('user_profiles.status_new')
            : I18n.t('user_profiles.status_edited')}
        </td>
      );
    }

    return (
      <td className="table-link-cell">
        <a href={article.url} target="_blank" rel="noopener noreferrer">
          {I18n.t('articles.view')}
        </a>
      </td>
    );
  };

  return (
    <div className="user-articles">
      <div className="user-articles__navigation">
        <Link to={`/users/${encodedUsername}`} className="button ghost small">
          ← {I18n.t('users.back_to_profile')}
        </Link>
      </div>
      {coursesData.length === 0 ? (
        <div className="user-articles__empty-state">
          <h3>{title}</h3>
          <p>{I18n.t('user_profiles.no_articles_edited')}</p>
        </div>
      ) : (
        <>
          <div className="user-articles__header">
            <h3>{title}</h3>
            <ProfileDownloadButtons
              username={username}
              section={metric || 'articles'}
              data={{ username, articles_by_course: filteredCoursesData }}
            />
          </div>
          {showFilters && (
            <div
              className="user-articles__filters"
              style={{
                display: 'flex',
                justifyContent: 'space-between',
                alignItems: 'center',
                gap: '12px',
                flexWrap: 'wrap',
                margin: '16px 0 24px',
              }}
            >
              <b>{I18n.t('articles.filter_text')}</b>
              <div style={{ display: 'flex', gap: '12px', flexWrap: 'wrap' }}>
                {showNewnessFilter && (
                  <select
                    className="filter-articles"
                    value={newnessFilter}
                    onChange={onNewnessChange}
                  >
                    <option value="new">{I18n.t('articles.filter.new')}</option>
                    <option value="existing">{I18n.t('articles.filter.existing')}</option>
                    <option value="both">{I18n.t('articles.filter.new_and_existing')}</option>
                  </select>
                )}
                {showWikiFilter && (
                  <select
                    className="filter-articles"
                    value={wikiFilterToValue(wikiFilter)}
                    onChange={onWikiChange}
                  >
                    <option value="all">{I18n.t('articles.filter.wiki_all')}</option>
                    {wikiOptions.map(option => (
                      <option key={option.value} value={option.value}>{option.label}</option>
                    ))}
                  </select>
                )}
              </div>
            </div>
          )}

          {hasNoFilteredResults ? (
            <div className="user-articles__empty-state">
              <h3>{title}</h3>
              <p>{I18n.t('user_profiles.no_articles_match')}</p>
            </div>
          ) : (
            <div className="user-articles-list">
              {filteredCoursesData.map(courseGroup => (
                <section key={courseGroup.course_slug} className="course-articles-group user-details-course">
                  <div className="user-details-course__header">
                    <div>
                      <h4>{courseGroup.course_title}</h4>
                      <p>
                        {summaryLabel}: {' '}
                        <strong>
                          {metric === 'words' && (courseGroup.word_count != null ? courseGroup.word_count : '-')}
                          {metric === 'references' && (courseGroup.references_count != null ? courseGroup.references_count : '-')}
                          {metric !== 'words' && metric !== 'references' && (courseGroup.articles_edited || 0)}
                        </strong>
                      </p>
                    </div>
                    <a href={`/courses/${courseGroup.course_slug}`} className="button border" target="_blank" rel="noopener noreferrer">
                      {I18n.t(Features.wikiEd ? 'courses.view_page' : 'courses_generic.view_page')}
                    </a>
                  </div>
                  <div className="user-details-table-wrap">
                    <table className="table user-details-table">
                      <thead>
                        <tr>
                          {visibleColumns.map((column) => {
                            let thClass = '';
                            if (column === 'view') thClass = 'table-link-cell';
                            else if (column === 'words' || column === 'references' || column === 'language' || column === 'type') thClass = 'user-details-table__value';
                            return (
                              <th key={column} className={thClass}>{renderHeaderCell(column)}</th>
                            );
                          })}
                        </tr>
                      </thead>
                      <tbody>
                        {courseGroup.articles && courseGroup.articles.map(article => (
                          <tr key={article.article_id}>
                            {visibleColumns.map(column => (
                              <React.Fragment key={column}>
                                {renderBodyCell(article, column)}
                              </React.Fragment>
                            ))}
                          </tr>
                        ))}
                      </tbody>
                    </table>
                  </div>
                </section>
              ))}
            </div>
          )}
          <div className="user-articles__footer">
            <a href={`https://${contribWikiDomain}/wiki/Special:Contributions/${encodedUsername}`} target="_blank" rel="noopener noreferrer" className="button dark">
              {I18n.t('users.contributions_more')}
            </a>
          </div>
        </>
      )}
    </div>
  );
};

UserDetails.propTypes = {
  username: PropTypes.string.isRequired
};

export default UserDetails;