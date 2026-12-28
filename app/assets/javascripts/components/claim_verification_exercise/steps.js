/*
  The step of the fact-verification exercise that happens before the
  verification form: choosing one of the round's claims. The form's own steps
  are declared server-side in config/claim_verification_exercise.yml and arrive
  with their headings already composed, so this is the only one the client
  numbers itself.

  Numbering works the same way on both sides — derived from position, not written
  into the copy — and continues across the boundary: the config's
  `first_step_number` must be the next number after the steps listed here.
*/

const PRE_FORM_STEPS = ['select_claim'];

// "Step 1: Choose claim to verify", using the same format string the form's
// steps compose (see ClaimVerification::FormStep#heading).
export const stepHeading = id => I18n.t('claim_verification.step_heading', {
  number: PRE_FORM_STEPS.indexOf(id) + 1,
  name: I18n.t(`claim_verification.step_${id}`),
});
