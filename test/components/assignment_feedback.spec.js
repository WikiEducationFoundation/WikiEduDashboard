import React from 'react';
import { renderToStaticMarkup } from 'react-dom/server.node';
import Assignment from '../../app/assets/javascripts/components/assignments/assignment';

jest.mock('../../app/assets/javascripts/components/common/feedback', () => (
  ({ assignment }) => `Feedback for ${assignment.username}`
));

it('opens feedback for the editor when a reviewer is listed first', () => {
  const assignments = [
    { article_id: 5, role: 1, user_id: 7, username: 'Reviewer' },
    { article_id: 5, role: 0, user_id: 8, username: 'Editor' }
  ];
  const course = { type: 'ClassroomProgramCourse', home_wiki: { language: 'en', project: 'wikipedia' } };
  const article = { formatted_title: 'Sea otter', project: 'wikipedia', rating: 'Stub' };
  const row = renderToStaticMarkup(
    <Assignment assignmentGroup={assignments} course={course} article={article} />
  );
  expect(row).toContain('Feedback for Editor');
});
