const { List } = window;

const tagTable = document.getElementById('course-tags');
if (tagTable) {
  const tags = new List(tagTable, {
    page: tagTable.tBodies[0].rows.length,
    valueNames: [{ data: ['tag', 'count', 'start'] }]
  });
  tags.on('sortComplete', () => {
    tagTable.querySelector('th[aria-sort]')?.removeAttribute('aria-sort');
    const active = tagTable.querySelector('.sort.asc, .sort.desc');
    active.closest('th').setAttribute('aria-sort', active.classList.contains('asc') ? 'ascending' : 'descending');
  });
}

document.onreadystatechange = () => {
  if (document.readyState === 'complete') {
    // Find tables with rows with data-link attribute, then make them clickable
    document.querySelector('tr[data-link]')?.addEventListener('click', (e) => {
      // skip if a button was clicked (used for other actions)
      if (e.target.tagName === 'BUTTON') return;

      const loc = e.currentTarget.dataset.link;
      if (e.metaKey || (window.navigator.userAgentData?.platform?.toLowerCase().includes('win') && e.ctrlKey)) {
      window.open(loc, '_blank');
      } else {
        window.location = loc;
      }
      return false;
    });
  }
  // Course sorting
  // only sort if there are tables to sort
  let courseList;
  if (isTableValid('#courses') && !window.DISABLE_COURSES_LISTJS) {
    courseList = new List('courses', {
      page: 500,
      valueNames: [
        'title', 'school', 'revisions', 'characters', 'references', 'average-words', 'views',
        'reviewed', 'students', 'creation-date', 'ungreeted', 'untrained', 'start-date'
      ]
    });
  } else if (isTableValid('#courses') && window.DISABLE_COURSES_LISTJS) {
    document.querySelectorAll('#courses_table th[data-backend-column]').forEach((th) => {
      th.addEventListener('click', (e) => {
        const thEl = e.currentTarget;
        const backendColumn = thEl.getAttribute('data-backend-column');
        const defaultOrder = thEl.getAttribute('data-default-order') || 'asc';
        const urlParams = new URLSearchParams(window.location.search);
        const currentSort = urlParams.get('sort');
        const currentDirection = urlParams.get('direction');

        let newDirection = defaultOrder;
        if (currentSort === backendColumn) {
          newDirection = currentDirection === 'asc' ? 'desc' : 'asc';
        } else if (thEl.classList.contains('asc')) {
          // Column is sorted asc via default (no URL params) — toggle to desc
          newDirection = 'desc';
        } else if (thEl.classList.contains('desc')) {
          // Column is sorted desc via default (no URL params) — toggle to asc
          newDirection = 'asc';
        }

        urlParams.set('sort', backendColumn);
        urlParams.set('direction', newDirection);
        urlParams.delete('page');
        window.location.search = urlParams.toString();
      });
    });
  }

  // Course Results sorting
  // only sort if there are tables to sort
  let courseResultList;
  if (isTableValid('#course_results')) {
    courseResultList = new List('course_results', {
      page: 500,
      valueNames: [
        'title', 'school', 'revisions', 'characters', 'references', 'average-words', 'views',
        'reviewed', 'students', 'creation-date', 'ungreeted', 'untrained', 'start-date'
      ]
    });
  }

  // Campaign sorting
  // only sort if there are tables to sort
  let campaignList;
  if (isTableValid('#campaigns')) {
    campaignList = new List('campaigns', {
      page: 500,
      valueNames: [
        'title', 'num-courses', 'articles-created', 'articles-edited', 'characters', 'references', 'views', 'students', 'creation-date'
      ]
    });
  }

  // Article sorting
  // only sort if there are tables to sort
  let articlesList;
  if (isTableValid('#campaign-articles') && !window.DISABLE_ARTICLES_LISTJS) {
    articlesList = new List('campaign-articles', {
      page: 10000,
      valueNames: [
        'title', 'views', 'char_added', 'references', 'lang_project', 'course_title'
      ]
    });
  } else if (isTableValid('#campaign-articles') && window.DISABLE_ARTICLES_LISTJS) {
    document.querySelectorAll('#campaign-articles table th[data-backend-column]').forEach((th) => {
      th.style.cursor = 'pointer';
      th.addEventListener('click', (e) => {
        const thEl = e.currentTarget;
        const backendColumn = thEl.getAttribute('data-backend-column');
        const defaultOrder = thEl.getAttribute('data-default-order') || 'asc';
        const urlParams = new URLSearchParams(window.location.search);
        const currentSort = urlParams.get('sort');
        const currentDirection = urlParams.get('direction');

        let newDirection = defaultOrder;
        if (currentSort === backendColumn) {
          newDirection = currentDirection === 'asc' ? 'desc' : 'asc';
        } else if (thEl.classList.contains('asc')) {
          newDirection = 'desc';
        } else if (thEl.classList.contains('desc')) {
          newDirection = 'asc';
        }

        urlParams.set('sort', backendColumn);
        urlParams.set('direction', newDirection);
        urlParams.delete('page');
        window.location.search = urlParams.toString();
      });
    });
  }

  // Student sorting
  // only sort if there are tables to sort
  let studentsList;
  if (isTableValid('#users') && !window.DISABLE_USERS_LISTJS && document.querySelector('#users .list')) {
    studentsList = new List('users', {
      page: 10000,
      valueNames: [
        'username', 'revision-count', 'title'
      ]
    });
  } else if (isTableValid('#users') && window.DISABLE_USERS_LISTJS) {
    document.querySelectorAll('#users_table th[data-backend-column]').forEach((th) => {
      th.addEventListener('click', (e) => {
        const thEl = e.currentTarget;
        const backendColumn = thEl.getAttribute('data-backend-column');
        const defaultOrder = thEl.getAttribute('data-default-order') || 'asc';
        const urlParams = new URLSearchParams(window.location.search);
        const currentSort = urlParams.get('sort');
        const currentDirection = urlParams.get('direction');

        let newDirection = defaultOrder;
        if (currentSort === backendColumn) {
          newDirection = currentDirection === 'asc' ? 'desc' : 'asc';
        } else if (thEl.classList.contains('asc')) {
          newDirection = 'desc';
        } else if (thEl.classList.contains('desc')) {
          newDirection = 'asc';
        }

        urlParams.set('sort', backendColumn);
        urlParams.set('direction', newDirection);
        urlParams.delete('page');
        window.location.search = urlParams.toString();
      });
    });
  }

  function isTableValid(selector) {
    const tables = document.querySelectorAll(`${selector} table`);
    if (tables.length === 0) return false;

    let isValid = false;
    tables.forEach((table) => {
      const tbody = table.querySelector('tbody');
      if (tbody && tbody.children.length > 0) {
        isValid = true;
      }
    });
    return isValid;
  }

  // for use on campaign/programs page
  const removeCourseBtn = document.querySelectorAll('.remove-course');
  for (let i = 0; i < removeCourseBtn.length; i += 1) {
    removeCourseBtn[i]?.addEventListener('click', (e) => {
        const confirmed = window.confirm(I18n.t('campaign.confirm_course_removal', {
          title: e.target.dataset.title,
          campaign_title: e.target.dataset.campaignTitle
        }));
        if (!confirmed) {
          e.preventDefault();
        }
    });
  }

  const deleteCourseBtn = document.getElementsByClassName('delete-course-from-campaign')[0];
  if (deleteCourseBtn) {
    deleteCourseBtn.addEventListener('click', (e) => {
      const enteredTitle = window.prompt(I18n.t('courses.confirm_course_deletion', { title: e.target.dataset.title }));
      if (!enteredTitle) {
        e.preventDefault();
      } else if (enteredTitle.trim() !== e.target.dataset.title.trim()) {
        e.preventDefault();
        alert(I18n.t('courses.confirm_course_deletion_failed', { title: enteredTitle }));
      }
   });
}

  return document.querySelectorAll('select.sorts').forEach(item => item?.addEventListener('change', function () {
    const rel = this.getAttribute('rel');
    let backendTableSelector = null;
    if (window.DISABLE_COURSES_LISTJS && rel === 'courses') {
      backendTableSelector = '#courses_table';
    } else if (window.DISABLE_USERS_LISTJS && rel === 'users') {
      backendTableSelector = '#users_table';
    } else if (window.DISABLE_ARTICLES_LISTJS && rel === 'campaign-articles') {
      backendTableSelector = '#campaign-articles table';
    }

    if (backendTableSelector) {
      const sortValue = this.value;
      const th = document.querySelector(`${backendTableSelector} th[data-sort="${sortValue}"][data-backend-column]`);
      if (th) {
        const backendColumn = th.getAttribute('data-backend-column');
        const defaultOrder = th.getAttribute('data-default-order') || 'asc';

        const urlParams = new URLSearchParams(window.location.search);
        const currentSort = urlParams.get('sort');
        const currentDirection = urlParams.get('direction');

        let newDirection = defaultOrder;
        if (currentSort === backendColumn) {
          newDirection = currentDirection === 'asc' ? 'desc' : 'asc';
        } else {
          newDirection = this.options[this.selectedIndex].getAttribute('rel') || defaultOrder;
        }

        urlParams.set('sort', backendColumn);
        urlParams.set('direction', newDirection);
        urlParams.delete('page');
        window.location.search = urlParams.toString();
      }
      return;
    }

    const list = (() => {
      switch (this.getAttribute('rel')) {
        case 'courses': return courseList;
        case 'course_results': return courseResultList;
        case 'campaigns': return campaignList;
        case 'campaign-articles': return articlesList;
        case 'users': return studentsList;
        default: break;
      }
    })();

    if (list) {
      return list.sort(this?.value, {
        order: this.options[this.selectedIndex].getAttribute('rel')
      });
    }
  }));
};
