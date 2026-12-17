# frozen_string_literal: true

module ClaimVerification
  # One claim of the Fact Verification exercise's rounds, as
  # config/claim_verification_rounds.yml writes it out: the claim's own fields
  # and the feedback for each verdict on it.
  #
  # A claim is identified by its revision, sentence and footnote (on the file's wiki),
  # never by a database id, so the file means the same thing in every
  # environment. That is also how the claim harvester tells claims apart
  # (HarvestRevisionClaims), so where the claim was harvested already, it is
  # the harvested VerificationClaim.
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
      [mw_rev_id, sentence, fields['ref_id']]
    end

    # Whether this VerificationClaim, on the rounds' wiki, is this claim.
    def matches?(claim)
      identity == [claim.mw_rev_id, claim.sentence, claim.ref_id]
    end

    # The VerificationClaim attributes to create this claim with, less its wiki.
    def attributes
      fields.slice('article_title', 'mw_rev_id', 'ref_id', 'sentence', 'context',
                   'cite_text', 'source_url', 'archive_url')
    end

    # How developer-facing messages name this claim.
    def label
      "#{fields['article_title']} (revision #{mw_rev_id})"
    end
  end
end
