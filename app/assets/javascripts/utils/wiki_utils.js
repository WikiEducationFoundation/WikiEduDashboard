import ArticleUtils from './article_utils';

const toWikiDomain = (wiki) => {
  const language = (wiki.language) ? `${wiki.language}.` : 'www.';
  const subdomain = (wiki.project === 'wikisource' && !wiki.language) ? '' : language;
  return `${subdomain}${wiki.project}.org`;
};

const formatOption = (wiki) => {
  return {
    value: JSON.stringify(wiki),
    label: toWikiDomain(wiki)
  };
};

const trackedWikisMaker = (course) => {
  let trackedWikis = [];
  if (course.wikis) {
    trackedWikis = course.wikis.map((wiki) => {
      wiki.language = wiki.language || 'www'; // for multilingual wikis language is null
      return formatOption(wiki);
    });
  }
  return trackedWikis;
};

// Splits a wiki-namespace key into its wiki domain and namespace id.
// The domain is everything before the trailing '-namespace-<id>', so it can
// contain hyphens, eg.: 'cbk-zam.wikipedia.org-namespace-0'
// => { wiki: 'cbk-zam.wikipedia.org', namespace: '0' }
const parseWikiNamespaceKey = (key) => {
  const match = key.match(/^(.+)-namespace-(-?\d+)$/);
  if (!match) return { wiki: key, namespace: undefined };
  return { wiki: match[1], namespace: match[2] };
};

// Gives label for wiki-namespace stats
// eg.: 'en.wikibooks.org-namespace-102' => 'en.wikibooks.org - Cookbook'
const wikiNamespaceLabel = (wiki_domain, namespace) => {
  if (namespace === undefined) return wiki_domain;
  // The project is the part before '.org', eg. 'en.wikibooks.org' or 'wikisource.org'
  const project = wiki_domain.split('.').at(-2);
  let ns_label = ArticleUtils.NamespaceIdMapping[namespace];
  if (ns_label && typeof (ns_label) !== 'string') ns_label = ns_label[project];
  if (!ns_label) return `${wiki_domain} - ${namespace}`;
  return `${wiki_domain} - ${I18n.t(`namespace.${ns_label}`)}`;
};

const getArticleUrl = (wiki, title) => {
  const language = wiki.language || 'www';
  const project = wiki.project;
  const domain = `${language}.${project}.org`;
  return `https://${domain}/wiki/${title}`;
};

const getDiffUrl = (revision) => {
  return `https://${toWikiDomain(revision.wiki)}/w/index.php?diff=${revision.revid}`;
};

export { trackedWikisMaker, formatOption, toWikiDomain, parseWikiNamespaceKey, wikiNamespaceLabel, getArticleUrl, getDiffUrl };
