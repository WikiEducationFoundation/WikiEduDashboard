window.DISABLE_USERS_LISTJS = true;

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

  const programSelect = document.getElementById('program_select');
  if (programSelect && typeof TomSelect !== 'undefined') {
    new TomSelect(programSelect, {
      plugins: ['remove_button'],
      placeholder: programSelect.dataset.placeholder || '',
      allowEmptyOption: true
    });
  }

  document.querySelector('#clear_filters')?.addEventListener('click', () => {
    const form = document.getElementById('campaign_users_search_form');
    if (!form) return;

    const fields = form.querySelectorAll('input, select');
    fields.forEach((field) => {
      if (field.name === 'sort' || field.name === 'direction') return;
      field.disabled = true;
    });
    form.action = `${form.action.replace(/#.*$/, '')}#users_table`;
    form.submit();
  });
});
