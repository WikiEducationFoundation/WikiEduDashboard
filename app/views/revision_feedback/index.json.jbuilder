# frozen_string_literal: true

json.rating @rating
json.suggestions @feedback do |message|
  json.message message
end
json.custom @user_feedback do |feedback|
  json.message feedback.text
  json.messageId feedback.id
  json.userId feedback.user_id
  if @can_view_status && @instructor_ids.include?(feedback.user_id)
    json.addressed feedback.addressed
    json.canAddress @can_address
  end
end
