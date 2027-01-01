# frozen_string_literal: true

# == Schema Information
#
# Table name: assignments
#
#  id            :integer          not null, primary key
#  created_at    :datetime
#  updated_at    :datetime
#  user_id       :integer
#  course_id     :integer
#  article_id    :integer
#  article_title :string(255)
#  role          :integer
#  wiki_id       :integer
#  sandbox_url   :text(65535)
#  flags         :text(65535)
#

require_dependency "#{Rails.root}/lib/article_utils"
require_dependency "#{Rails.root}/lib/assignment_pipeline"

#= Assignment model
class Assignment < ApplicationRecord
  include MediawikiUrlHelper

  belongs_to :user
  belongs_to :course
  belongs_to :article
  belongs_to :wiki
  has_many :assignment_suggestions, dependent: :destroy

  # The uniqueness constraint for assignments is done with a validation instead
  # of a unique index so that :article_title is case-sensitive.
  validates_uniqueness_of :article_title, scope: %i[course_id user_id role wiki_id],
                                          case_sensitive: true

  INVALID_CHARACTER_MATCHER = /\A[^{}\[\]\t<>]+\Z/
  validates :article_title, format: { with: INVALID_CHARACTER_MATCHER }
  LEADING_COLON_MATCHER = /\A[^:]/
  validates :article_title, format: { with: LEADING_COLON_MATCHER }
  SPECIAL_PAGE_MATCHER = /\A(?!Special:).*/
  validates :article_title, format: { with: SPECIAL_PAGE_MATCHER }
  scope :assigned, -> { where(role: 0) }
  scope :reviewing, -> { where(role: 1) }
  # Available Articles: editing assignments not yet claimed by any user
  scope :available, -> { where(role: 0, user_id: nil) }

  before_validation :set_defaults_and_normalize
  before_save :set_sandbox_url
  after_commit :reassign_sandbox, if: :editing?

  serialize :flags, type: Hash

  delegate :status, to: :assignment_pipeline
  delegate :status_updated_at, to: :assignment_pipeline
  delegate :update_status, to: :assignment_pipeline
  delegate :all_statuses, to: :assignment_pipeline
  delegate :draft_sandbox_status, to: :assignment_pipeline
  delegate :bibliography_sandbox_status, to: :assignment_pipeline
  delegate :outline_sandbox_status, to: :assignment_pipeline
  delegate :update_sandbox_status, to: :assignment_pipeline
  delegate :peer_review_sandbox_status, to: :assignment_pipeline

  #############
  # CONSTANTS #
  #############
  module Roles
    ASSIGNED_ROLE  = 0
    REVIEWING_ROLE = 1
  end

  ROLE_NAMES = {
    Roles::ASSIGNED_ROLE => 'Editing',
    Roles::REVIEWING_ROLE => 'Reviewing'
  }.freeze

  ####################
  # Instance methods #
  ####################
  def article_url
    "#{wiki.base_url}/wiki/#{url_encoded_mediawiki_title article_title}"
  end

  # A sibling assignment is an assignment for a different user,
  # but for the same Article in the same course.
  def sibling_assignments
    Assignment
      .where(course_id:, article_id:)
      .where.not(id:)
      .where.not(user: user_id)
  end

  def editing?
    role == Roles::ASSIGNED_ROLE
  end

  def reviewing?
    role == Roles::REVIEWING_ROLE
  end

  # MySQL may match titles that differ only by case. They can be different wiki pages.
  def other_article_assignments
    Assignment.where(course_id:, wiki_id:, article_title:).where.not(user_id: nil)
              .where.not(id:).order(:id).select { |other| other.article_title == article_title }
  end

  def sandbox_pagename
    URI.decode_www_form_component sandbox_url.gsub("#{wiki.base_url}/wiki/", '')
  # Fallback for cases where the URL doesn't match URI's requirements
  rescue ArgumentError
    sandbox_url.gsub("#{wiki.base_url}/wiki/", '')
  end

  def bibliography_pagename
    "#{sandbox_pagename}/Bibliography"
  end

  def outline_pagename
    "#{sandbox_pagename}/Outline"
  end

  def peer_review_pagename
    # This same url pattern is used elsewhere; search for `_Peer_Review`.
    # Ideally, we would remove this duplicated logic and use the Assignment
    # as the single source for the review URL.
    "#{sandbox_pagename}/#{user.username}_Peer_Review"
  end

  def update_sandbox_url(new_url)
    return unless new_url
    return unless user
    flags.delete(:former_editor_sandbox)
    update(sandbox_url: new_url)
  end

  def editable_by?(editing_user)
    return true if user_id == editing_user.id
    editing_user.can_edit?(course)
  end

  def default_sandbox_url(username = nil)
    language = wiki.language || 'www'
    project = wiki.project || 'wikipedia'
    base_url = "https://#{language}.#{project}.org/wiki"
    encoded_title = url_encoded_mediawiki_title(article_title)
    username_to_use = username || user.username

    "#{base_url}/User:#{username_to_use}/#{encoded_title}"
  end

  private

  def assignment_pipeline
    @pipeline ||= AssignmentPipeline.new(assignment: self)
  end

  def set_defaults_and_normalize
    self.wiki_id ||= course.home_wiki.id
    return if article_title.nil?
    return unless new_record? || article_title_changed?

    self.article_title = if article_title.include?('%')
                           CGI.unescape(article_title.gsub('+', '%2B'))
                         else
                           article_title
                         end
    self.article_title = ArticleUtils.format_article_title(article_title, wiki)
  end

  def set_sandbox_url
    return unless user
    return if sandbox_url.present?
    # Keep sharing with legacy assignments that have no role, never with a review.
    existing = other_article_assignments.find { |other| !other.reviewing? }
    self.sandbox_url = existing&.sandbox_url || default_sandbox_url
    flags.delete(:former_editor_sandbox)
    if existing && existing.flags[:former_editor_sandbox] == sandbox_url
      flags[:former_editor_sandbox] = sandbox_url
    end
  end

  def reassign_sandbox
    return unless destroyed? || saved_change_to_user_id?
    ReassignSandbox.new(self)
  end
end
