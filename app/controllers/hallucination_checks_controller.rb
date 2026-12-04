# frozen_string_literal: true

require_dependency "#{Rails.root}/app/services/create_hallucination_check"
# The AI tools page, rendered here to show an error, lists the AI detectors.
require_dependency "#{Rails.root}/lib/ai/ai_detector"

# GPTZero hallucination checks, requested from the admin AI tools page. A check
# runs in the background (HallucinationCheckWorker); its page refreshes until
# the check finishes.
class HallucinationChecksController < ApplicationController
  before_action :require_admin_permissions

  def create
    creator = CreateHallucinationCheck.new(url: params[:article_or_diff_url],
                                           plain_text: params[:plain_text],
                                           requester: current_user)
    return redirect_to hallucination_check_path(creator.check) if creator.check

    @hallucination_error = creator.error
    @hallucination_checks = HallucinationCheck.recent
    render 'ai_tools/show', status: :unprocessable_content
  end

  def show
    @check = HallucinationCheck.find(params[:id])
    @presenter = GptzeroHallucinationPresenter.new(@check.result, document: @check.document)
  end
end
