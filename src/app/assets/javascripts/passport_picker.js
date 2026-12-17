(function(document) {
  'use strict';

  function lookup(root, select, picker) {
    var current;
    var status = root.querySelector('[data-lookup-status]');
    var result = root.querySelector('[data-lookup-result]');
    var link = root.querySelector('[data-full-guide]');
    // Restore the server-rendered Guide when Back returns a frozen page.
    if (!link) {
      var original = result.firstElementChild;
      window.addEventListener('pageshow', function(event) {
        if (!event.persisted) return;
        select.value = original ? original.dataset.passport : '';
        picker.restore();
        if (original) result.replaceChildren(original);
      });
    }
    select.form.querySelector('[type=submit]').hidden = true;
    select.form.addEventListener('submit', function(event) { event.preventDefault(); });

    select.addEventListener('change', async function() {
      if (current) current.abort();
      current = null;
      var code = select.value;
      var option = select.selectedOptions[0];
      result.replaceChildren();
      status.classList.remove('visually-hidden');
      status.textContent = '';
      if (link) {
        link.hidden = true;
        link.removeAttribute('href');
      }
      if (!code || !option || !option.dataset.guide) return;
      if (!link) {
        window.location.assign(option.dataset.guide);
        return;
      }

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
        if (!card || card.dataset.passport !== code || card.dataset.locale !== document.documentElement.lang) {
          throw new Error('Unexpected answer');
        }
        result.replaceChildren(card);
        status.classList.add('visually-hidden');
        status.textContent = card.querySelector('h3').textContent;
      } catch (error) {
        if (current === request && select.value === code) status.textContent = root.dataset.failure;
      } finally {
        clearTimeout(timer);
      }
    });
  }

  function enhance(select) {
    if (select.hidden || !select.id) return;
    var root = document.getElementById('passport-picker').content.firstElementChild.cloneNode(true);
    var input = root.querySelector('input');
    var results = root.querySelector('[role=listbox]');
    var status = root.querySelector('[role=status]');
    input.id = select.id + '_search';
    results.id = select.id + '_results';
    status.id = select.id + '_status';
    input.setAttribute('aria-controls', results.id);
    input.setAttribute('aria-describedby', status.id);
    input.required = select.required;
    if (select.classList.contains('header-passport-select')) root.classList.add('header-picker');
    var labels = Array.from(select.labels);
    if (!labels.length) input.setAttribute('aria-label', results.getAttribute('aria-label'));
    var items = Array.from(select.options).filter(function(option) {
      return option.value && !option.disabled;
    }).map(function(option) { return { code: option.value, name: option.text }; });
    var picker = new App.SearchableSelect(root, select, items, {
      search: new App.SelectSearch(items, document.documentElement.lang, {}),
      code: function(item) { return item.code; }
    });
    select.required = false;
    select.hidden = true;
    labels.forEach(function(label) { label.htmlFor = input.id; });
    select.after(root);
    var container = select.closest('[data-passport-lookup]');
    if (container) lookup(container, select, picker);
  }

  // Session headers and modal forms can be replaced without a page load.
  function initialize(node) {
    var selector = 'select[data-about-passport], select[name="passport_code"], select[name$="[passport_code]"]';
    if (node.matches(selector)) enhance(node);
    node.querySelectorAll(selector).forEach(enhance);
  }

  function start() {
    if (!document.getElementById('passport-picker')) return;
    initialize(document.body);
    new MutationObserver(function(records) {
      records.forEach(function(record) {
        if (record.target.closest('[role=listbox]')) return;
        record.addedNodes.forEach(function(node) {
          if (node.nodeType === 1 && node.isConnected) initialize(node);
        });
      });
    }).observe(document.body, { childList: true, subtree: true });
  }
  if (document.readyState === 'loading') document.addEventListener('DOMContentLoaded', start);
  else start();
})(document);
