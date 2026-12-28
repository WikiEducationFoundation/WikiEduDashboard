# frozen_string_literal: true

module ClaimVerification
  # One claim of the Fact Verification exercise's rounds, as
  # config/claim_verification_rounds.yml writes it out: the claim's own fields
  # and the feedback for each verdict on it.
  #
  # A claim is identified by its revision and sentence (on the file's wiki),
  # never by a database id, so the file means the same thing in every
  # environment. Its footnote only breaks ties: the harvester stores the
  # footnote id from the diff's HTML (HarvestRevisionClaims), which numbers
  # footnotes differently from the full revision the file's `ref_id` comes
  # from, so a harvested record rarely has the declared footnote id.
  DeclaredClaim = Data.define(:fields, :feedback) do
    def self.from_config(config)
      new(fields: config.except('feedback'), feedback: config['feedback'] || {})
    end

    def mw_rev_id
      fields['mw_rev_id']
    end

    def sentence
      fields['sentence']
    end

    def identity
      [mw_rev_id, sentence]
    end

    # Whether this VerificationClaim, on the rounds' wiki, is this claim, with
    # whatever footnote id it was harvested with.
    def matches?(claim)
      claim.mw_rev_id == mw_rev_id && claim.sentence == sentence
    end

    # Whether it is this claim with the declared footnote id, too.
    def exact?(claim)
      matches?(claim) && claim.ref_id == fields['ref_id']
    end

    # The VerificationClaim attributes to create this claim with, less its wiki.
    def attributes
      fields.slice('article_title', 'mw_rev_id', 'ref_id', 'sentence', 'context',
                   'cite_text', 'source_url', 'archive_url')
    end

    # Corrections belong only on the copy shown to students and instructors.
    def display_attributes
      attributes.merge('sentence' => fields['display_sentence'].presence || sentence)
    end

    # How developer-facing messages name this claim.
    def label
      "#{fields['article_title']} (revision #{mw_rev_id})"
    end
  end
end
