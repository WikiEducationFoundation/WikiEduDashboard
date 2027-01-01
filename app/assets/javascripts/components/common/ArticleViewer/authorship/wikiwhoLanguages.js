// Keep the same Wikipedia editions enabled during the switch to wikiwho_rust.
// The new server accepts additional languages, but the previous server only
// supports these editions if we need to switch back.
export const WIKIWHO_LANGUAGES = [
  'af', 'als', 'ar', 'az', 'be', 'bg', 'bn', 'bs', 'ce', 'cs',
  'cy', 'da', 'de', 'dsb', 'el', 'en', 'eo', 'es', 'et', 'eu',
  'fa', 'fi', 'fr', 'gl', 'he', 'hi', 'hr', 'hu', 'ia', 'id',
  'it', 'ja', 'ka', 'kk', 'ko', 'ku', 'lt', 'lv', 'mk', 'ml',
  'mr', 'ms', 'mt', 'ne', 'nl', 'no', 'pl', 'pt', 'ro', 'ru',
  'sh', 'simple', 'sk', 'sl', 'sq', 'sr', 'sv', 'sw', 'ta', 'te',
  'tg', 'th', 'tl', 'tr', 'uk', 'ur', 'uz', 'vec', 'vi', 'zh',
];

// WhoColor only covers Wikipedia. Other projects (Wiktionary, Wikisource, etc.)
// have no authorship data even when their language code appears above.
export const isWikiwhoSupported = article => (
  article.project === 'wikipedia' && WIKIWHO_LANGUAGES.includes(article.language)
);

export default WIKIWHO_LANGUAGES;
