import URLBuilder from '@components/common/ArticleViewer/utils/URLBuilder';

const WIKIWHO_DOMAIN = 'https://wikiwho-rs.wmcloud.org';

// Builds the URLs the authorship/WhoColor feature needs: the WikiWho coloring
// endpoint and the MediaWiki user-id query. Extends the shell's URLBuilder so it
// inherits wikiURL() (used by the user query); the shell never imports this.
export class AuthorshipURLBuilder extends URLBuilder {
  wikiwhoColorURL(lastRevisionId) {
    const { language, title } = this.article;

    if (!language) throw new TypeError('Article language is missing!');
    if (!title) throw new TypeError('Article title is missing!');

    // Explicit /0 for the current revision keeps a trailing number in the
    // title (e.g. User:Foo/20240501) from being read as a revision id.
    const revisionId = lastRevisionId || 0;
    const url = `${WIKIWHO_DOMAIN}/${language}/whocolor/v1.0.0-beta/${encodeURIComponent(title)}/${revisionId}/`;
    return url;
  }

  wikiUserQueryURL(users = this.users) {
    if (!users || !users.length) throw new TypeError('No users provided!');

    const base = `${this.wikiURL()}/w/api.php`;
    const params = encodeURIComponent(users.join('|'));
    const url = `${base}?action=query&list=users&format=json&ususers=`;
    return encodeURI(url) + params;
  }
}

export default AuthorshipURLBuilder;
