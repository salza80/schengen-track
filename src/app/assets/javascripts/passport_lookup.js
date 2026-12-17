(function(window, document) {
  'use strict';

  // The edge cache expires at the review deadline, but an open or restored
  // document can live longer. Use the same absolute deadline as Rails.
  function watchConditions(result) {
    var timer;
    function refresh() {
      clearTimeout(timer);
      var next = Infinity;
      var now = Date.now();
      result.querySelectorAll('.passport-conditions [data-expires-at]').forEach(function(note) {
        var remaining = Date.parse(note.dataset.expiresAt) - now;
        if (remaining > 0) next = Math.min(next, remaining);
        else {
          var list = note.parentElement;
          note.remove();
          if (!list.childElementCount) list.remove();
        }
      });
      // Keep long deadlines within the browser's signed 32-bit timer range.
      if (Number.isFinite(next)) timer = setTimeout(refresh, Math.min(next, 2147483647));
    }
    window.addEventListener('pageshow', refresh);
    document.addEventListener('visibilitychange', refresh);
    refresh();
    return refresh;
  }

  window.App.PassportLookup = function(root, select, picker) {
    var status = root.querySelector('[data-lookup-status]');
    var result = root.querySelector('[data-lookup-result]');
    var link = root.querySelector('[data-full-guide]');
    var refreshConditions = watchConditions(result);
    select.form.querySelector('[type=submit]').hidden = true;
    select.form.addEventListener('submit', function(event) { event.preventDefault(); });

    if (!link) {
      // The URL and page metadata still represent the original Guide until navigation.
      var original = result.firstElementChild;
      function restoreGuide() {
        select.value = original ? original.dataset.passport : '';
        picker.restore();
        if (original) result.replaceChildren(original);
        refreshConditions();
      }
      window.addEventListener('pageshow', function(event) {
        if (event.persisted) restoreGuide();
      });
      picker.onDismiss(function() {
        if (!select.value) restoreGuide();
      });
      select.addEventListener('change', function() {
        var option = select.selectedOptions[0];
        if (!select.value) result.replaceChildren();
        else if (original && original.dataset.passport === select.value) restoreGuide();
        else if (option && option.dataset.guide) window.location.assign(option.dataset.guide);
      });
      return;
    }

    var current;
    select.addEventListener('change', loadAnswer);
    async function loadAnswer() {
      if (current) current.abort();
      current = null;
      var code = select.value;
      var option = select.selectedOptions[0];
      result.replaceChildren();
      refreshConditions();
      status.classList.remove('visually-hidden');
      status.textContent = '';
      link.hidden = true;
      link.removeAttribute('href');
      if (!code || !option || !option.dataset.guide) return;

      link.href = option.dataset.guide;
      link.hidden = false;
      status.textContent = root.dataset.loading;
      var request = new AbortController();
      current = request;
      var timer = setTimeout(function() { request.abort(); }, 12000);
      try {
        var response = await fetch(root.dataset.endpoint.replace('CODE', encodeURIComponent(code)), {
          credentials: 'omit', signal: request.signal, redirect: 'error'
        });
        if (!response.ok) throw new Error('Unavailable');
        var fragment = window.DOMPurify.sanitize(await response.text(), { RETURN_DOM_FRAGMENT: true, ADD_ATTR: ['target'] });
        if (current !== request || select.value !== code) return;
        var card = fragment.querySelector('.passport-result-card');
        var heading = card && card.querySelector('h3');
        if (!heading || !card.querySelector('.passport-verification a') ||
            card.dataset.passport !== code || card.dataset.locale !== document.documentElement.lang) {
          throw new Error('Unexpected answer');
        }
        result.replaceChildren(card);
        refreshConditions();
        status.classList.add('visually-hidden');
        status.textContent = heading.textContent;
      } catch (error) {
        if (current === request && select.value === code) status.textContent = root.dataset.failure;
      } finally {
        clearTimeout(timer);
        if (current === request) current = null;
      }
    }

    return function retry() {
      if (!current && !result.firstElementChild) loadAnswer();
    };
  };
})(window, document);
