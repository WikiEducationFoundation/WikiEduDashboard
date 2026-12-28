import React, { useEffect, useState } from 'react';
import PropTypes from 'prop-types';
import { connect } from 'react-redux';
import UserUtils from '~/app/assets/javascripts/utils/user_utils.js';

import ArticleScroll from '@components/common/ArticleViewer/authorship/ArticleScroll';

const ArticleViewerLegend = ({ article, users, colors, status, allUsers, failureMessage, contributingEditorIds }) => {
  const [userLinks, setUserLinks] = useState('');
  const [usersStatus, setUsersStatus] = useState('');

  useEffect(() => {
    if (users) {
      const scrollBox = document.querySelector('#article-scrollbox-id');
      const scroller = new ArticleScroll(scrollBox);

      setUserLinks(users.map((user, i) => {
        // Tokens indicate authorship even when the only annotations are hidden.
        const hasContribution = contributingEditorIds?.has(String(user.userid));
        const isClickable = status === 'ready' && scroller.hasTarget(user.name);
        const showTooltip = status !== 'loading' && !isClickable;
        const userLink = UserUtils.userTalkUrl(user.name, article.language, article.project);
        const fullUserRecord = allUsers.find(_user => _user.username === user.name);
        const realName = fullUserRecord && fullUserRecord.real_name;
        const colorClass = colors[i];

        const handleScroll = () => {
          // Start screen-reader navigation at the same run we scrolled to.
          const run = scroller.scrollTo(user.name, scrollBox);
          if (!run) return;
          run.setAttribute('tabindex', '-1');
          run.focus({ preventScroll: true });
        };

        // Accessible label for the scroll button, tailored by state
        const scrollAriaLabel = isClickable
          ? I18n.t('users.scroll_to_users_edits', { username: user.name })
          : undefined;

        // Common wrapper class
        const wrapperClassNames = [
          'article-viewer-legend',
          (isClickable ? 'user-legend-name' : ''),
          (isClickable ? colorClass : ''),
          (showTooltip ? 'tooltip-trigger' : '')
        ].filter(Boolean).join(' ');

        // Base button element: focusable, screen-reader friendly
        const scrollButton = isClickable && (
          <button
            type="button"
            className="article-viewer-legend-button"
            onClick={handleScroll}
            aria-label={scrollAriaLabel}
          >
            <img className="user-legend-hover" style={{ color: 'transparent' }} src="/assets/images/arrow.svg" alt="" width="30px" height="20px" />
          </button>
        );

        const plainUserLink = (
          <a href={userLink} title={realName || user.name} target="_blank" rel="noopener noreferrer">
            {user.name}
          </a>
        );

        return (
          <div key={`legend-${user.name}`} className={wrapperClassNames}>
            {showTooltip && (
              <p className="tooltip large" id="popup-style">
                {hasContribution
                  ? I18n.t('users.contributions_not_highlighted', { username: user.name })
                  : I18n.t('users.no_highlighting', { editor: user.name })}
              </p>
            )}
            {plainUserLink}
            {scrollButton}
            {showTooltip && <span className="tooltip-indicator-article-viewer" />}
          </div>
        );
      }));
    } else {
      setUserLinks(<div className="article-viewer-legend authorship-loading"> &nbsp; &nbsp; </div>);
    }
  }, [users, status, contributingEditorIds, allUsers, article.language, article.project]);

  useEffect(() => {
    if (status === 'loading') {
      setUsersStatus(
        <div>
          <div className="article-viewer-legend authorship-loading"> &nbsp; &nbsp; </div>
          <div className="article-viewer-legend authorship-status">{I18n.t('users.loading_authorship_data')}</div>
          <div className="article-viewer-legend authorship-loading"> &nbsp; &nbsp; </div>
        </div>
      );
    } else if (status === 'failed') {
      setUsersStatus(<div className="article-viewer-legend authorship-status-failed">{I18n.t('users.authorship_data_not_fetched')}: {failureMessage}</div>);
    } else if (status === 'ready') {
      setUsersStatus('');
    }
  }, [status]);

  return (
    <div className="user-legend-wrap">
      <div className="article-viewer-legend">{I18n.t('users.edits_by')}&nbsp;</div>
      {userLinks}
      {usersStatus}
    </div>
  );
};

ArticleViewerLegend.propTypes = {
  article: PropTypes.object,
  users: PropTypes.array,
  colors: PropTypes.array,
  contributingEditorIds: PropTypes.instanceOf(Set),
  status: PropTypes.string
};

const mapStateToProps = state => ({
  allUsers: state.users.users
});

export default connect(mapStateToProps)(ArticleViewerLegend);
