# frozen_string_literal: true

# Generic alert email, used by any alert type that doesn't have its own mailer.
# An alert type can replace the default details section with its own partial at
# app/views/alert_mailer/types/_<alert_type>.html.haml, e.g. _ai_spike_alert.html.haml.
class AlertMailer < ApplicationMailer
  helper AlertMailerHelper

  def self.send_alert_email(alert, recipient)
    return unless Features.email?
    alert(alert, recipient).deliver_now
  end

  def alert(alert, recipient)
    @recipient = recipient
    @alert = alert
    @type = @alert.type
    @message = @alert.message
    @resolvable = @alert.resolvable?
    @details = @alert.details || {}
    @type_partial = type_partial
    params = { to: @recipient.email,
               subject: "#{@type}: #{@alert.main_subject}" }
    params[:reply_to] = @alert.reply_to unless @alert.reply_to.nil?
    mail(params)
  end

  private

  TYPE_PARTIALS_PATH = 'alert_mailer/types'
  def type_partial
    name = @type.underscore
    return unless lookup_context.exists?(name, [TYPE_PARTIALS_PATH], true)
    "#{TYPE_PARTIALS_PATH}/#{name}"
  end
end
