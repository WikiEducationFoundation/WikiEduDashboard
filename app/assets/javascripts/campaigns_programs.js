window.DISABLE_COURSES_LISTJS = true;

document.addEventListener('DOMContentLoaded', () => {
  const toggleAdvancedSearchBtn = document.getElementById('toggle_advanced_search');
  const advancedSearchFields = document.getElementById('advanced_search_fields');

  if (toggleAdvancedSearchBtn && advancedSearchFields) {
    toggleAdvancedSearchBtn.addEventListener('click', () => {
      advancedSearchFields.classList.toggle('hidden');
      const icon = toggleAdvancedSearchBtn.querySelector('.icon');
      if (icon) {
        if (advancedSearchFields.classList.contains('hidden')) {
          icon.classList.remove('icon-arrow-up');
          icon.classList.add('icon-arrow-down');
        } else {
          icon.classList.remove('icon-arrow-down');
          icon.classList.add('icon-arrow-up');
        }
      }
    });
  }

  if (typeof TomSelect !== 'undefined') {

    new TomSelect('#school_select', {
      plugins: ['remove_button'],
      placeholder: `${I18n.t('assignments.select')} ${I18n.t('courses_generic.creator.course_school')}...`,
      allowEmptyOption: true
    });
  }

  // This controls the date display format for flatpickr.
  // Additional locales can be registered in main.js (flatpickrLocales)
  // and added to the isLatin check below as needed.
  const isLatin = ['es', 'pt'].some(l => locale.startsWith(l));
  const currentLocale = locale.split('-')[0];
  const dateFormat = isLatin ? 'd/m/Y' : 'm/d/Y';

  const setupDateRangePickers = (startSelector, endSelector) => {
    const startInput = document.querySelector(startSelector);
    const endInput = document.querySelector(endSelector);
    if (!startInput || !endInput) return;

    const baseConfig = {
      altInput: true,
      altFormat: dateFormat,
      dateFormat: 'Y-m-d',
      locale: isLatin ? currentLocale : 'default',
      allowInput: true
    };

    let endPicker;
    const startPicker = flatpickr(startInput, {
      ...baseConfig,
      defaultDate: startInput.value || null,
      maxDate: endInput.value || null,
      onChange(selectedDates) {
        if (endPicker) {
          endPicker.set('minDate', selectedDates[0] || null);
        }
      }
    });

    endPicker = flatpickr(endInput, {
      ...baseConfig,
      defaultDate: endInput.value || null,
      minDate: startInput.value || null,
      onChange(selectedDates) {
        startPicker.set('maxDate', selectedDates[0] || null);
      }
    });
  };

  setupDateRangePickers('#creation_start', '#creation_end');
  setupDateRangePickers('#start_date_start', '#start_date_end');

  document.querySelector('#clear_filters')?.addEventListener('click', () => {
    const form = document.getElementById('campaign_search_form');
    const fields = form.querySelectorAll('input, select');
    fields.forEach((field) => {
      if (field.name === 'sort' || field.name === 'direction') return;
      field.disabled = true;
    });
    form.action = `${form.action.replace(/#.*$/, '')}#courses_table`;
    form.submit();
  });
});
