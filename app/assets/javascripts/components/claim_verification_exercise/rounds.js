/*
  Helpers for the exercise's rounds (config/claim_verification_rounds.yml), as
  the server sends them in the exercise state: numbered from 1, each with its
  claims and, once done, the response that finished it.
*/

// The line saying which round the student is on, e.g. "Claim 2 of 3".
export const roundProgress = (number, total) => (
  I18n.t('claim_verification.round_progress', { number, total })
);

// The round the student is on now, or undefined once all are done.
export const currentRound = state => (
  state.rounds.find(round => round.number === state.current_round)
);

// Whether a response's latest verdict is "I was unable to determine", which
// never finishes a round and can't be disagreed with.
export const isUndetermined = response => response?.answers?.verdict === 'undetermined';
