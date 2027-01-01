import '../testHelper';
import { formatOption, toWikiDomain, trackedWikisMaker, parseWikiNamespaceKey, wikiNamespaceLabel } from '../../app/assets/javascripts/utils/wiki_utils';


describe('formatOption', () => {
  test(
    'formats wiki data',
    () => {
      const wikiData = {
        language: 'en',
        project: 'wikipedia'
      };
      const result = formatOption(wikiData);
      expect(result).toStrictEqual({ label: 'en.wikipedia.org', value: '{"language":"en","project":"wikipedia"}' });
    }
  );
});

describe('url', () => {
  test(
    'if language is specified, return language as subdomain',
    () => {
      const wikiData = {
        language: 'en',
        project: 'wikipedia'
      };
      const result = toWikiDomain(wikiData);
      expect(result).toStrictEqual('en.wikipedia.org');
    }
  );
  test(
    'if no language specified and project is wikipedia, returns www as subdomain',
    () => {
      const wikiData = {
        language: null,
        project: 'wikipedia'
      };
      const result = toWikiDomain(wikiData);
      expect(result).toStrictEqual('www.wikipedia.org');
    }
  );
  test(
    'if no language specified and project is wikisource, returns url without subdomain',
    () => {
      const wikiData = {
        language: null,
        project: 'wikisource'
      };
      const result = toWikiDomain(wikiData);
      expect(result).toStrictEqual('wikisource.org');
    }
  );
});

describe('trackedWikisMaker', () => {
  test(
    'if course includes wikis data, creates an array of tracked Wikis objects',
    () => {
      const course = {
        wikis: [{
          language: 'en',
          project: 'wikipedia'
        }, {
          language: null,
          project: 'wikipedia'
        }]
      };
  const result = trackedWikisMaker(course);
  expect(result).toStrictEqual([{ label: 'en.wikipedia.org', value: '{"language":"en","project":"wikipedia"}' }, { label: 'www.wikipedia.org', value: '{"language":"www","project":"wikipedia"}' }]);
    }
  );
  test(
    'if course does not include wikis data, returns an empty array',
    () => {
      const course = 'no Wikis here';
      const result = trackedWikisMaker(course);
      expect(result).toStrictEqual([]);
    }
  );
});

describe('wikiNamespaceLabel', () => {
  test(
    'returns the label in form of \'wiki - namespace\' for a tracked namespace.',
    () => {
      const wiki_domain = 'en.wikibooks.org';
      const namespace = 102;
      const result = wikiNamespaceLabel(wiki_domain, namespace);
      const expected = 'en.wikibooks.org - Cookbook';
      expect(result).toBe(expected);
    });
  test(
    'returns the wiki and namespace id for an unrecognised namespace',
    () => {
      expect(wikiNamespaceLabel('en.wikipedia.org', 9999)).toBe('en.wikipedia.org - 9999');
      expect(wikiNamespaceLabel('en.wikipedia.org', 102)).toBe('en.wikipedia.org - 102');
    });
  test(
    'labels project-specific namespaces for wikis whose domain has no language part',
    () => {
      expect(wikiNamespaceLabel('wikisource.org', 102)).toBe('wikisource.org - Author');
    });
  test(
    'labels namespaces for wikis whose language code contains a hyphen',
    () => {
      expect(wikiNamespaceLabel('zh-min-nan.wikisource.org', 102)).toBe('zh-min-nan.wikisource.org - Author');
    });
});

describe('parseWikiNamespaceKey', () => {
  test('splits a key into wiki domain and namespace id', () => {
    expect(parseWikiNamespaceKey('en.wikibooks.org-namespace-102'))
      .toStrictEqual({ wiki: 'en.wikibooks.org', namespace: '102' });
  });
  test('keeps hyphens that are part of the wiki domain', () => {
    expect(parseWikiNamespaceKey('cbk-zam.wikipedia.org-namespace-0'))
      .toStrictEqual({ wiki: 'cbk-zam.wikipedia.org', namespace: '0' });
    expect(parseWikiNamespaceKey('zh-min-nan.wikipedia.org-namespace-2'))
      .toStrictEqual({ wiki: 'zh-min-nan.wikipedia.org', namespace: '2' });
  });
  test('works for multilingual wiki domains', () => {
    expect(parseWikiNamespaceKey('www.wikidata.org-namespace-146'))
      .toStrictEqual({ wiki: 'www.wikidata.org', namespace: '146' });
  });
  test('returns the whole key as the wiki when there is no namespace part', () => {
    expect(parseWikiNamespaceKey('www.wikidata.org'))
      .toStrictEqual({ wiki: 'www.wikidata.org', namespace: undefined });
  });
});
