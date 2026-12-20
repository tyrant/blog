(() => {
  if (!window.CMS) window.CMS = {};

  window.CMS.blizzardNextRepost = (root = document) => {
    const container = document.getElementById('next-repost-suggestion');
    if (container) {
      container.querySelectorAll('form').forEach((form) => bindForm(form, onFormSuccess));
      container.querySelectorAll('[data-next-slot-url]').forEach(suggestSlot);
    }

    // The Quotations list records each quotation's Notes in place too.
    root.querySelectorAll('form[data-quotation-note-form]').forEach((form) => {
      if (!form.closest('#next-repost-suggestion')) bindForm(form, onQuotationNoteSuccess);
    });

    root.querySelectorAll('.regenerate-suggestion').forEach((button) => {
      if (button.dataset.regenerateBound) return;
      button.dataset.regenerateBound = 'true';
      button.addEventListener('click', () => regenerate(button));
    });
  };

  // Fills in the next free time, unless one was typed while it was being found.
  function suggestSlot(input) {
    const url = input.dataset.nextSlotUrl;
    const status = input.form.querySelector('.next-slot-status');
    delete input.dataset.nextSlotUrl;

    fetch(url, { headers: { Accept: 'application/json' } })
      .then((response) => response.json())
      .then(({ slot }) => {
        if (!input.value) input.value = slot;
        status.remove();
      })
      .catch(() => { status.textContent = 'Couldn’t find a free time. Pick one yourself.'; });
  }

  function bindForm(form, onSuccess) {
    if (form.dataset.blizzardAjaxBound) return;
    form.dataset.blizzardAjaxBound = 'true';
    form.addEventListener('submit', (event) => {
      event.preventDefault();
      submitForm(form, onSuccess);
    });
  }

  function submitForm(form, onSuccess) {
    const status = statusEl(form);
    // The button is disabled while the request runs and re-enabled once it
    // settles, success or failure. rails-ujs (loaded for the main site's forms)
    // also disables a data-disable-with button 13ms after any submit, expecting a
    // navigation to reset it; the always-async Add manually button opts out of
    // that, so a reply faster than 13ms can't leave it disabled.
    const button = form.querySelector('[type="submit"]');
    if (button) button.disabled = true;
    status.textContent = '';
    status.classList.remove('text-danger');

    fetch(form.action, {
      method: 'POST',
      body: new FormData(form),
      headers: { Accept: 'application/json' },
    })
      .then((response) => response.json().then((data) => ({ ok: response.ok, data })))
      .then(({ ok, data }) => {
        if (ok && data.success) {
          onSuccess(form, data, status);
        } else {
          status.textContent = data.error || 'Could not save.';
          status.classList.add('text-danger');
        }
      })
      .catch(() => {
        status.textContent = 'Network error.';
        status.classList.add('text-danger');
      })
      .finally(() => {
        if (button) button.disabled = false;
      });
  }

  function onFormSuccess(form, data, status) {
    if (data.history_html) {
      const history = document.querySelector('#next-repost-suggestion .blizzard-history');
      if (history) history.outerHTML = data.history_html;
    }
    // A scheduled suggestion is done: the form gives way to a confirmation, so
    // it can't be scheduled twice by accident.
    if (data.scheduled) {
      const done = document.createElement('p');
      done.className = 'small text-success mb-1';
      done.textContent = `${data.scheduled} Regenerate for the next suggestion.`;
      form.replaceWith(done);
      return;
    }
    if ('html' in data) {
      const container = document.getElementById('next-repost-suggestion');
      const textEl = container && container.querySelector('.blizzard-text');
      const htmlEl = container && container.querySelector('.blizzard-html');
      if (textEl) textEl.textContent = data.text;
      if (htmlEl) htmlEl.innerHTML = data.html;
      status.textContent = 'Recorded & re-seeded!';
    } else if (data.warning) {
      status.textContent = data.warning;
      status.classList.add('text-danger');
    } else {
      status.textContent = 'Recorded!';
    }
    form.reset();
    if (!data.warning) setTimeout(() => { status.textContent = ''; }, 2500);
  }

  // Swaps the quotation's reposts line for the fresh one the server rendered.
  function onQuotationNoteSuccess(form, data, status) {
    const reposts = form.closest('[data-id]')?.querySelector('.quotation-reposts');
    if (reposts && data.reposts_html) reposts.outerHTML = data.reposts_html;
    status.textContent = 'Recorded!';
    form.reset();
    setTimeout(() => { status.textContent = ''; }, 2500);
  }

  function statusEl(form) {
    let el = form.querySelector('.blizzard-ajax-status');
    if (!el) {
      el = document.createElement('span');
      el.className = 'blizzard-ajax-status small ml-2';
      form.appendChild(el);
    }
    return el;
  }

  function regenerate(button) {
    const container = document.getElementById('next-repost-suggestion');
    if (!container) return;

    const buttons = container.querySelectorAll('.regenerate-suggestion');
    buttons.forEach((each) => { each.disabled = true; });
    fetch(button.dataset.url, { headers: { Accept: 'text/html' } })
      .then((response) => response.text())
      .then((html) => {
        container.innerHTML = html;
        window.CMS.clipboard(container);
        window.CMS.blizzardNextRepost(container);
      })
      .finally(() => { buttons.forEach((each) => { each.disabled = false; }); });
  }
})();
