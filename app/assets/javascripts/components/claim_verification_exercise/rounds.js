/*
  Helpers for the exercise's rounds (config/claim_verification_rounds.yml), as
  the server sends them in the exercise state: numbered from 1, each with its
  claims and, once done, the response that finished it.
*/

// One round's claim, labelled by its place in the exercise: "Claim 2 of 3".
export const roundProgress = (number, total) => (
  I18n.t('claim_verification.round_progress', { number, total })
);

// How far the student has got: "1/3 claims verified" counts the rounds done,
// so it reads 0/3 on the first claim and 3/3 at the end.
export const claimsVerified = (verified, total) => (
  I18n.t('claim_verification.claims_verified', { verified, total })
);

// The round the student is on now, or undefined once all are done.
export const currentRound = state => (
  state.rounds.find(round => round.number === state.current_round)
);

// Whether a response's latest verdict is "I was unable to determine", which
// never finishes a round and can't be disagreed with.
export const isUndetermined = response => response?.answers?.verdict === 'undetermined';
