// A search or filter form marked data-ajax-list="#container" fetches just its
// list and swaps it into the container, rather than reloading the page. Its
// controller answers an XHR with the list's partial alone. The address bar
// follows, so a reload shows the same list.
(() => {
  if (!window.CMS) window.CMS = {};

  window.CMS.ajaxList = (root = document) => {
    root.querySelectorAll('form[data-ajax-list]').forEach((form) => {
      if (form.dataset.ajaxListBound) return;
      form.dataset.ajaxListBound = 'true';
      form.addEventListener('submit', (event) => {
        event.preventDefault();
        load(form);
      });
      // Clear puts each field back to its data-default and searches again.
      form.querySelectorAll('[data-ajax-list-clear]').forEach((link) => {
        link.addEventListener('click', (event) => {
          event.preventDefault();
          form.querySelectorAll('[data-default]').forEach((field) => { field.value = field.dataset.default; });
          load(form);
        });
      });
    });
  };

  // The form's values, leaving out blanks and defaults so the address stays short.
  function query(form) {
    const params = new URLSearchParams();
    Array.from(form.elements).forEach((field) => {
      if (!field.name || field.disabled || field.value === '') return;
      if (field.dataset.default !== undefined && field.value === field.dataset.default) return;
      params.append(field.name, field.value);
    });
    return params;
  }

  function load(form) {
    const container = document.querySelector(form.dataset.ajaxList);
    const params = query(form);
    const url = form.action.split('?')[0] + (params.toString() ? `?${params}` : '');
    if (!container) {
      window.location.assign(url);
      return;
    }

    const button = form.querySelector('[type="submit"]');
    if (button) button.disabled = true;
    container.style.opacity = '0.5';
    fetch(url, { headers: { 'X-Requested-With': 'XMLHttpRequest', Accept: 'text/html' }, credentials: 'same-origin' })
      .then((response) => {
        // A redirect means the session lapsed (sign-in page): load it properly.
        if (!response.ok || response.redirected) throw new Error(`list fetch ${response.status}`);
        return response.text();
      })
      .then((html) => {
        container.innerHTML = html;
        window.history.replaceState(window.history.state, '', url);
        afterSwap(form, container, params);
      })
      .catch(() => { window.location.assign(url); })
      .finally(() => {
        if (button) button.disabled = false;
        container.style.opacity = '';
      });
  }

  function afterSwap(form, container, params) {
    window.CMS.clipboard(container);
    window.CMS.blizzardNextRepost(container);
    window.CMS.quotationsSort.dispose();
    window.CMS.quotationsSort.init();

    const list = container.querySelector('[data-filtered]');
    form.querySelectorAll('[data-ajax-list-clear]').forEach((link) => {
      link.hidden = !list || list.dataset.filtered !== 'true';
    });

    // Forms and links elsewhere on the page that return to the list after
    // saving now return to this one, from its first page.
    const listParams = new URLSearchParams(params);
    listParams.set('page', '1');
    document.querySelectorAll('[data-list-param]').forEach((field) => {
      field.value = listParams.get(field.dataset.listParam) || '';
    });
    document.querySelectorAll('a[data-list-link]').forEach((link) => {
      link.href = `${link.pathname}?${listParams}`;
    });
  }
})();
