import React, { useState, useRef } from 'react';
import PropTypes from 'prop-types';
import { useDispatch, useSelector } from 'react-redux';
import { addressSuggestion, fetchFeedback, postUserFeedback, deleteUserFeedback } from '../../actions/feedback_action.js';
import API from '../../utils/api.js';
import useOutsideClick from '../../hooks/useOutsideClick.js';

const SuggestionStatus = ({ suggestion, assignmentId }) => {
  const dispatch = useDispatch();
  const [saving, setSaving] = useState(false);
  if (suggestion.addressed == null) return null;
  if (suggestion.addressed) return <strong role="status">{I18n.t('courses.suggestion_addressed')}</strong>;
  if (!suggestion.canAddress) return <strong>{I18n.t('courses.suggestion_pending')}</strong>;

  const markAddressed = async () => {
    setSaving(true);
    await dispatch(addressSuggestion(assignmentId, suggestion.messageId));
    setSaving(false);
  };

  return (
    <button type="button" className="button dark small" disabled={saving} onClick={markAddressed}>
      {I18n.t('courses.mark_suggestion_addressed')}
    </button>
  );
};

SuggestionStatus.propTypes = {
  assignmentId: PropTypes.number.isRequired,
  suggestion: PropTypes.object.isRequired
};

const Feedback = ({ assignment, username, current_user, course, showUsername = false }) => {
  const [show, setShow] = useState(false);
  const [feedbackSent, setFeedbackSent] = useState(false);
  const [feedbackInput, setFeedbackInput] = useState('');
  const [showFeedbackForm, setShowFeedbackForm] = useState(false);
  const inputRef = useRef(null);

  const dispatch = useDispatch();
  const feedback = useSelector(state => state.feedback);

  const hide = () => {
    setShow(false);
  };
  const ref = useOutsideClick(hide);

  const titleParam = () => {
    if (assignment.article_id) {
      return assignment.article_title;
    }
    return `User:${username}/sandbox`;
  };

  const handleFeedbackInputChange = (event) => {
    setFeedbackInput(event.target.value);
  };

  const handleFeedbackSubmit = (event) => {
    const givenFeedback = feedbackInput;
    setFeedbackInput('');
    dispatch(postUserFeedback(assignment.id, givenFeedback, current_user.id));
    event.preventDefault();
  };

  const handleSubmit = (event) => {
    const subject = `/revision_feedback?title=${titleParam()}`;
    const body = inputRef.current.value;
    setFeedbackSent('sending');
    API.postFeedbackFormResponse(subject, body).then(() => {
      setFeedbackSent(true);
    }, () => {
      setFeedbackSent(false);
      alert(I18n.t('courses.suggestions_failed'));
    });
    event.preventDefault();
  };

  const handleRemove = (id, arrayId) => {
    dispatch(deleteUserFeedback(assignment.id, id, arrayId));
  };

  const showFeedbackInput = () => {
    setShowFeedbackForm(true);
  };

  const showHandler = () => {
    setShow(true);
    dispatch(fetchFeedback(titleParam(), assignment.id));
  };

  const feedbackLabel = I18n.t('courses.feedback');
  const label = showUsername ? `${feedbackLabel} (${username})` : feedbackLabel;
  if (!show) {
    return (
      <div className={showUsername ? 'editor-feedback' : undefined}>
        <button type="button" onClick={showHandler} className="button dark small">{label}</button>
      </div>
    );
  }

  let submitFeedback;
  if (feedbackSent === true) {
    submitFeedback = I18n.t('courses.suggestions_sent');
  } else if (feedbackSent === 'sending') {
    submitFeedback = I18n.t('courses.suggestions_sending');
  } else {
    submitFeedback = <input className="button dark small" type="submit" value="Submit" />;
  }

  const data = feedback[assignment.id];
  let rating = '';
  let messages = [];
  let customMessages = [];
  const feedbackList = [];
  const userSuggestionList = [];
  let titleElement;
  let feedbackBody = (
    <div className="feedback-body">
      <p>{I18n.t('courses.feedback_loading')}</p>
    </div>
  );
  let feedbackForm;
  let feedbackButton;
  let customSuggestionsForm;

  if (assignment.article_id) {
    titleElement = <a className="my-assignment-title" target="_blank" href={assignment.article_url}>{assignment.article_title}</a>;
  } else {
    const wikiLanguage = assignment.language || course.home_wiki.language || 'www';
    const wikiProject = assignment.project || course.home_wiki.project || 'wikipedia';
    const wikiDomain = `${wikiLanguage}.${wikiProject}.org`;
    const sandboxUrl = `https://${wikiDomain}/wiki/User:${username}/sandbox`;
    titleElement = <a className="my-assignment-title" target="_blank" href={sandboxUrl}>{`User:${username}/sandbox`}</a>;
  }

  if (data) {
    messages = data.suggestions;
    rating = data.rating;
    customMessages = data.custom;

    for (let i = 0; i < messages.length; i += 1) {
      feedbackList.push(<li key={i.toString()}>{messages[i].message}</li>);
    }

    if (!showFeedbackForm) {
      feedbackButton = <button type="button" onClick={showFeedbackInput} className="button dark">{I18n.t('courses.suggestions_feedback')}</button>;
    } else {
      feedbackForm = (
        <form onSubmit={handleSubmit}>
          <textarea className="feedback-form" rows="1" cols="150" ref={inputRef} placeholder={I18n.t('courses.suggestions_feedback')} />
          {submitFeedback}
        </form>
      );
    }

    let automatedSuggestions;
    if (rating != null && messages.length > 0) {
      automatedSuggestions = (
        <div>
          <p>
            {I18n.t(`suggestions.suggestion_docs.${rating.toLowerCase() || '?'}`)}
          </p>
          <h5>{I18n.t('courses.features_feedback')}</h5>
          <ul>
            {feedbackList}
          </ul>
          {feedbackButton}
          {feedbackForm}<br />
        </div>
      );
    }

    customMessages.forEach((suggestion, index) => {
      userSuggestionList.push(
        <li key={suggestion.messageId}>
          {suggestion.message}{' '}
          <SuggestionStatus suggestion={suggestion} assignmentId={assignment.id} />
          {suggestion.userId === current_user?.id && (
            <button type="button" style={{ marginLeft: '20px' }} className="button dark small" onClick={() => handleRemove(suggestion.messageId, index)}>
              {I18n.t('courses.delete_suggestion')}
            </button>
          )}
        </li>
      );
    });

    // Input box to input custom feedback
    customSuggestionsForm = (
      <form onSubmit={handleFeedbackSubmit} className="feedback-form-container">
        <textarea className="feedback-form" rows="1" cols="150" onChange={handleFeedbackInputChange} value={feedbackInput} placeholder={I18n.t('courses.user_suggestions_prompt')} />
        <input className="button dark small" type="submit" value="Add Suggestion" />
      </form>
    );

    feedbackBody = (
      <div className="feedback-body">
        {titleElement}
        <hr />
        {rating != null && (
          <div>
            <h5>{`${I18n.t('courses.rating_feedback')} ${rating}`}</h5>
            <p className="rating-description">
              {I18n.t(`articles.rating_docs.${rating.toLowerCase() || '?'}`, { class: rating.toLowerCase() || '' })}
            </p>
            {automatedSuggestions}
          </div>
        )}
        <h5>{I18n.t('courses.user_suggestions')}</h5>
        <ul>{userSuggestionList}</ul>
        {current_user?.id && customSuggestionsForm}
      </div>
    );
  }

  return (
    <div className="article-viewer feedback" ref={ref}>
      <div className="feedback-close-container">
        <button type="button" onClick={hide} className="feedback-close icon-close" aria-label={I18n.t('application.close')} />
      </div>
      <h2>{label}</h2>
      {feedbackBody}
    </div>
  );
};

Feedback.propTypes = {
  assignment: PropTypes.object.isRequired,
  username: PropTypes.string.isRequired,
  showUsername: PropTypes.bool,
  course: PropTypes.object.isRequired
};

export default Feedback;
