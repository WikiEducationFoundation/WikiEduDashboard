import React from 'react';
import { renderToStaticMarkup } from 'react-dom/server.node';
import Assignment from '../../app/assets/javascripts/components/assignments/assignment';

jest.mock('../../app/assets/javascripts/components/common/feedback', () => (
  ({ assignment }) => `Feedback for ${assignment.username}`
));

const renderRow = (assignments) => {
  const course = { type: 'ClassroomProgramCourse', home_wiki: { language: 'en', project: 'wikipedia' } };
  const article = { formatted_title: 'Sea otter', project: 'wikipedia', rating: 'Stub' };
  return renderToStaticMarkup(
    <Assignment assignmentGroup={assignments} course={course} article={article} />
  );
};

const reviewer = { id: 1, article_id: 5, role: 1, user_id: 7, username: 'Reviewer' };
const editor = { id: 2, article_id: 5, role: 0, user_id: 8, username: 'Editor' };

it('opens feedback for the editor when a reviewer is listed first', () => {
  const row = renderRow([reviewer, editor]);
  expect(row).toContain('Feedback for Editor');
  expect(row).not.toContain('Feedback for Reviewer');
});

it('offers feedback for each editor of a shared article', () => {
  const bob = { ...editor, id: 3, user_id: 9, username: 'Bob' };
  const row = renderRow([reviewer, editor, bob]);
  expect(row).toContain('Feedback for Bob');
  expect(row).toContain('Feedback for Editor');
  expect(row).not.toContain('Feedback for Reviewer');
});

it('still offers feedback when only a reviewer is assigned', () => {
  expect(renderRow([reviewer])).toContain('Feedback for Reviewer');
});

it('keeps sandbox feedback limited to a single assignment', () => {
  const sandbox = { ...editor, article_id: null };
  expect(renderRow([sandbox])).toContain('Feedback for Editor');
  expect(renderRow([sandbox, { ...reviewer, article_id: null }])).not.toContain('Feedback for');
});
