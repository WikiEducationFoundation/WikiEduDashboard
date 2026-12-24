# frozen_string_literal: true

# The outcome of checking a verdict or disagreeing with its feedback: the
# response, with whether the verdict was correct and the feedback for it, and
# whether that finished the whole exercise.
json.response do
  json.partial! 'response', response: @response
end
json.exercise_complete @exercise_complete
