import { visibleQuestions, missingRequired, answeredQuestions } from './formDefinition';

// A retired step or question is no longer asked, but answers recorded while it
// was asked must still read back under it.
describe('formDefinition with retired items', () => {
  const choice = (id, extra = {}) => ({
    id,
    type: 'choice',
    label: `${id}?`,
    required: true,
    options: [{ value: 'yes', label: 'Yes' }],
    ...extra,
  });

  const form = {
    steps: [
      { id: 'old_step', retired: true, questions: [choice('old_question')] },
      {
        id: 'current_step',
        questions: [
          choice('kept'),
          { id: 'old_notes', type: 'text', label: 'Notes', retired: true },
        ],
      },
    ],
  };

  it('asks nothing from a retired step', () => {
    expect(visibleQuestions(form.steps[0], {})).toEqual([]);
  });

  it('leaves a retired question out of the step it is in', () => {
    expect(visibleQuestions(form.steps[1], {}).map(q => q.id)).toEqual(['kept']);
  });

  it('does not require a retired question', () => {
    expect(missingRequired(form, {})).toEqual(['kept']);
  });

  it('still reads back an answer to a retired question', () => {
    const answers = { old_question: 'yes', kept: 'yes', old_notes: 'From before' };
    expect(answeredQuestions(form, answers).map(({ id, value }) => [id, value])).toEqual([
      ['old_question', 'Yes'],
      ['kept', 'Yes'],
      ['old_notes', 'From before'],
    ]);
  });
});
