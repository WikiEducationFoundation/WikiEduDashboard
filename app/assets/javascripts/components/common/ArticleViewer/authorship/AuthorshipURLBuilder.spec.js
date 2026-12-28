import { AuthorshipURLBuilder } from './AuthorshipURLBuilder';

describe('AuthorshipURLBuilder', () => {
  const defaults = {
    article: { language: 'en', project: 'wikipedia', title: 'Brown Bear, Brown Bear, What Do You See?' },
    users: ['user1', 'user2']
  };
  it('should be able to create a new instance of itself', () => {
    const helper = new AuthorshipURLBuilder({ article: defaults.article, users: defaults.users });
    expect(typeof helper).toEqual('object');
  });

  describe('#wikiwhoColorURL', () => {
    it('should create a wikiwhoColorURL when given a valid article', () => {
      const helper = new AuthorshipURLBuilder({ article: defaults.article });
      const expected = 'https://wikiwho-rs.wmcloud.org/en/whocolor/v1.0.0-beta/Brown%20Bear%2C%20Brown%20Bear%2C%20What%20Do%20You%20See%3F/0/';
      expect(helper.wikiwhoColorURL()).toEqual(expected);
    });
    it('keeps the requested revision separate from a slash in the title', () => {
      const article = { language: 'de', project: 'wikipedia', title: 'AC/DC' };
      const helper = new AuthorshipURLBuilder({ article });
      expect(helper.wikiwhoColorURL(1253430861)).toEqual(
        'https://wikiwho-rs.wmcloud.org/de/whocolor/v1.0.0-beta/AC%2FDC/1253430861/'
      );
    });
    it('should throw an error if the language is missing', () => {
      const article = { project: 'wikipedia', title: 'My Article' };
      const result = new AuthorshipURLBuilder({ article });
      expect(() => result.wikiwhoColorURL()).toThrow(TypeError);
    });
    it('should throw an error if the title is missing', () => {
      const article = { language: 'en', project: 'wikipedia' };
      const result = new AuthorshipURLBuilder({ article });
      expect(() => result.wikiwhoColorURL()).toThrow(TypeError);
    });
  });

  describe('#wikiUserQueryURL', () => {
    it('should create a wikiUserQueryURL when given a valid article and multiple users', () => {
      const helper = new AuthorshipURLBuilder({ article: defaults.article, users: defaults.users });
      const expected = 'https://en.wikipedia.org/w/api.php?action=query&list=users&format=json&ususers=user1%7Cuser2';
      expect(helper.wikiUserQueryURL()).toEqual(expected);
    });
    it('should create a wikiUserQueryURL when given a valid article and a single user', () => {
      const helper = new AuthorshipURLBuilder({ article: defaults.article, users: ['user1'] });
      const expected = 'https://en.wikipedia.org/w/api.php?action=query&list=users&format=json&ususers=user1';
      expect(helper.wikiUserQueryURL()).toEqual(expected);
    });
    it('should create a wikiUserQueryURL when given a valid article and users as an argument', () => {
      const users = ['user1', 'user2'];
      const helper = new AuthorshipURLBuilder({ article: defaults.article });
      const expected = 'https://en.wikipedia.org/w/api.php?action=query&list=users&format=json&ususers=user1%7Cuser2';
      expect(helper.wikiUserQueryURL(users)).toEqual(expected);
    });
    it('should throw an error if the project is missing', () => {
      const article = { language: 'en', title: 'My Article' };
      const result = new AuthorshipURLBuilder({ article, users: defaults.users });
      expect(() => result.wikiUserQueryURL()).toThrow(TypeError);
    });
    it('should throw an error if there are no users', () => {
      const result = new AuthorshipURLBuilder({ article: defaults.article });
      expect(() => result.wikiUserQueryURL()).toThrow(TypeError);
    });
  });
});
