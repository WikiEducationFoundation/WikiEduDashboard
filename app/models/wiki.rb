# frozen_string_literal: true

# == Schema Information
#
# Table name: wikis
#
#  id       :integer          not null, primary key
#  language :string(16)
#  project  :string(16)
#
require_dependency "#{Rails.root}/lib/wiki_api"
require_dependency "#{Rails.root}/lib/word_count"

class Wiki < ApplicationRecord
  has_many :articles
  has_many :assignments
  has_many :revisions
  has_many :courses_wikis, class_name: 'CoursesWikis'
  has_many :courses, through: :courses_wikis
  has_many :course_user_wiki_timeslices

  before_validation :ensure_valid_project
  after_validation :ensure_wiki_exists

  # Language / project combination must be unique
  validates_uniqueness_of :project, scope: :language, case_sensitive: false

  PROJECTS = %w[
    wikipedia
    wikibooks
    wikidata
    wikimedia
    wikinews
    wikiquote
    wikisource
    wikiversity
    wikivoyage
    wiktionary
  ].freeze
  validates_inclusion_of :project, in: PROJECTS

  # One place to look for recently-added languages:
  # https://incubator.wikimedia.org/wiki/Incubator:News
  # Last updated: 1 Dec 2026
  LANGUAGES = %w[
    aa ab ace ady af ak als alt am ami an ang ann anp ar arc ary arz as ast atj av avk awa ay az azb
    ba ban bar bat-smg bbc bcl bdr be be-tarask be-x-old bew bg bh bi bjn blk bm bn bo bol bpy br bs
    btm bug bxr ca cbk-zam cdo ce ceb ch cho chr chy ckb cmn co commons cr crh cs csb cu
    cv cy da dag de dga din diq dk dsb dtp dty dv dz ee egl el eml en eo epo es et eu ext fa fat
    ff fi fiu-vro fj fo fon fr frp frr fur fy ga gag gan gcr gd gl glk gn gom gor got gpe gsw
    gu guc gur guw gv ha hak haw he hi hif ho hr hsb ht hu hy hyw hz ia iba id ie ig igl ii ik ilo
    incubator inh io is isv it iu ja jam jbo jp jv
    ka kaa kab kai kaj kbd kbp kcg kg kge ki kj kk kl km kn knc ko
    koi kr krc ks ksh ku kus kv kw ky la lad lb lbe lez lfn lg li lij lld lmo ln lo lrc lt
    ltg lv lzh mad mag mai map-bms mdf meta mg mh mhr mi min minnan mk ml mn mni mnw mo mos mr mrj
    ms mt mus mwl my myv mzn na nah nan nap nb nds nds-nl ne new ng nia nl nn no nov nqo nr nrm
    nso nup nv ny oc olo om or os pa pag pam pap pcd pcm pdc pfl pi pih pl pms pnb pnt ppl ps
    pt pwn qu rki rm rmy rn ro roa-rup roa-tara rsk ru rue rup rw sa sah sat sc scn sco sd se
    sg sgs sh shi shn shy si simple sk skr sl sm smn sn so sq sr srn ss st stq su sv sw syl szl
    szy ta tay tcy tdd te tet tg th ti tig tk tl tly tn to tok tpi tr trv ts tt tum tw ty tyv udm
    ug uk ur uz ve vec vep vi vls vo vro w wa war wikipedia wo wuu xal xh xmf yi yo yue za
    zea zgh zh zh-cfr zh-classical zh-cn zh-min-nan zh-tw zh-yue zu
  ].freeze
  validates_inclusion_of :language, in: LANGUAGES + [nil]

  MULTILINGUAL_PROJECTS = {
    'wikidata' => 'www.wikidata.org',
    'wikisource' => 'wikisource.org'
  }.freeze

  PROJECTS_NAMESPACES = {
    wikipedia: [0, 2, 4, 6, 10, 12, 14, 118],
    wikibooks: [0, 2, 4, 6, 8, 10, 12, 14, 108, 102, 110],
    wikidata: [0, 2, 4, 6, 8, 10, 12, 14, 146],
    wikimedia: [0, 2, 4, 6, 8, 10, 12, 14],
    wikinews: [0, 2, 4, 6, 8, 10, 12, 14],
    wikiquote: [0, 2, 4, 6, 8, 10, 12, 14],
    wikisource: [0, 2, 4, 6, 8, 10, 12, 14, 100, 102, 104, 106, 250],
    wikiversity: [0, 2, 4, 6, 8, 10, 12, 14, 100, 102, 106],
    wikivoyage: [0, 2, 4, 6, 8, 10, 12, 14],
    wiktionary: [0, 2, 4, 6, 8, 10, 12, 14, 100, 106]
  }.freeze

  #################
  # Class methods #
  #################

  INTERWIKI_PREFIXES = {
    'w' => 'wikipedia',
    'wikt' => 'wiktionary',
    'q' => 'wikiquote',
    'b' => 'wikibooks',
    'n' => 'wikinews',
    's' => 'wikisource',
    'v' => 'wikiversity',
    'voy' => 'wikivoyage'
  }.freeze

  class << self
    # This provides fallback values for when a course is created without setting
    # an explicit home wiki language or project
    def default_wiki
      get_or_create language: ENV['wiki_language'], project: 'wikipedia'
    end

    def get_or_create(language:, project:)
      language = language_for_multilingual(language:, project:)
      find_or_create_by(language:, project:)
    end

    def language_for_multilingual(language:, project:)
      case project
      when 'wikidata'
        language = nil
      when 'wikisource'
        language = nil if language == 'www'
      when 'wikimedia'
        language = nil unless %w[incubator commons meta].include? language
      end
      language
    end

    # This method takes a title and if it is in an interwiki format,
    # it returns the title, project, and language.
    # e.g. "en:Article" => ["Article", "wikipedia", "en"]
    # e.g. "wikt:fr:Word" => ["Word", "wiktionary", "fr"]
    def parse_interwiki_format(article_title)
      return if article_title.nil?
      # Strip an optional leading colon, which in MediaWiki disables
      # category/image behavior but keeps the interwiki semantics.
      normalized = article_title.to_s
      normalized = normalized[1..] if normalized.start_with?(':')

      # Split once at the first colon into prefix and the rest.
      first_split = normalized.split(':', 2)
      return if first_split.length < 2
      prefix1 = first_split[0].downcase
      rest = first_split[1]

      # Special case for Meta-Wiki and Commons shorthands
      if prefix1 == 'm'
        return [rest, 'wikimedia', 'meta']
      elsif prefix1 == 'c'
        return [rest, 'wikimedia', 'commons']
      end

      # Case 1: project shorthand or project name (checked first to resolve
      # collisions where a prefix like 'w' or 'commons' appears in both
      # INTERWIKI_PREFIXES/PROJECTS and LANGUAGES).
      project_match = parse_project_prefix(prefix1, rest)
      return project_match if project_match

      # Case 2: language:title (eg, "en:Foo" or "fr:Category:Physics").
      parse_language_prefix(prefix1, rest)
    end

    private

    def parse_language_prefix(prefix1, rest)
      # We exclude project names here so that "Wikipedia:Foo" isn't treated
      # as an interwiki link with language "wikipedia".
      return [rest, 'wikipedia', prefix1] if Wiki::LANGUAGES.include?(prefix1) && !Wiki::PROJECTS.include?(prefix1)
    end

    def parse_project_prefix(prefix1, rest)
      return unless INTERWIKI_PREFIXES.key?(prefix1) || Wiki::PROJECTS.include?(prefix1)
      project = INTERWIKI_PREFIXES[prefix1] || prefix1

      # Multilingual projects (eg, wikidata) don't require a language.
      return [rest, project, nil] if MULTILINGUAL_PROJECTS.key?(project)

      # For language-specific projects (eg, wikipedia), try to parse a language
      # code as the next segment.
      second_split = rest.split(':', 2)
      return if second_split.empty?
      potential_lang = second_split[0].downcase

      if Wiki::LANGUAGES.include?(potential_lang) && second_split.length == 2
        return [second_split[1], project, potential_lang]
      end

      # If the project is wikimedia and we didn't match a language above,
      # it might be something like incubator or just a page on meta.
      return [rest, 'wikimedia', nil] if project == 'wikimedia'
    end
  end

  def domain
    if language
      "#{language}.#{project}.org"
    else
      MULTILINGUAL_PROJECTS[project]
    end
  end

  def base_url
    'https://' + domain
  end

  def api_url
    "#{base_url}/w/api.php"
  end

  def edits_enabled?
    ENV["edit_#{domain}"] == 'true'
  end

  def edit_templates
    @templates ||= YAML.safe_load_file(Rails.root + template_file_path)
  end

  def course_prefix
    edit_templates['course_prefix']
  end

  def string_prefix
    case project
    when 'wikipedia'
      'articles'
    when 'wikidata'
      'articles_wikidata'
    else
      'articles_generic'
    end
  end

  def bytes_per_word
    WordCount::BYTES_PER_WORD[domain]
  end

  # Helper for guard statements for features
  # that are only for English Wikipedia
  def en_wiki?
    language == 'en' && project == 'wikipedia'
  end

  private

  def template_file_path
    if project == 'wikipedia'
      "config/templates/#{ENV['dashboard_url']}_#{language}.yml"
    else
      "config/templates/#{ENV['dashboard_url']}_#{language}.#{project}.yml"
    end
  end

  #############
  # Callbacks #
  #############

  def ensure_valid_project
    # There are two special multilingual projects, which must have language == nil:
    # wikidata, and multilingual wikisource (www.wikisource.org).
    if project == 'wikidata'
      self.language = nil
      return
    end

    if project == 'wikisource' && ['www', nil].include?(language)
      self.language = nil
      return
    end

    raise InvalidWikiError, domain unless PROJECTS.include?(project)
    raise InvalidWikiError, domain unless LANGUAGES.include?(language)
  end

  def ensure_wiki_exists
    return if errors.any? # Skip this check if the wiki had a validation error.
    servername = fetch_servername
    raise InvalidWikiError, domain if servername.nil?
    raise InvalidWikiError, domain unless base_url == "https://#{servername}"
  end

  # Returns nil if siteinfo can't be read (e.g. a domain that redirects
  # to its Incubator page, which serves HTML instead of API JSON).
  def fetch_servername
    site_info = WikiApi.new(self).meta(:siteinfo)
    site_info&.data&.dig('general', 'servername')
  rescue StandardError
    nil
  end

  class InvalidWikiError < StandardError
    def initialize(domain, msg = 'Invalid Language/Project')
      @msg = msg
      @domain = domain
      super("#{msg}: #{domain}")
    end

    attr_reader :domain
  end
end
